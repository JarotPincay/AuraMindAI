import re
import unicodedata
from datetime import datetime, timedelta, timezone
from uuid import UUID

from sqlalchemy import select
from sqlalchemy.ext.asyncio import AsyncSession

from backend.app.models.vital import VitalSign
from backend.app.schemas.vitals import VitalSignCreate


STATE_PREFIX = "pressure_chat:"
MANAGED_USER_MESSAGE = "Solicitud de presión arterial gestionada en Registros."
MANAGED_ASSISTANT_MESSAGE = "Victoria respondió sobre el registro de presión arterial."
_PRESSURE = re.compile(r"\bpresion\b(?!\s+(?:social|laboral|de grupo))")
_REGISTER = re.compile(r"\b(?:anot\w*|registr\w*|guard\w*|agreg\w*|apunt\w*)\b")
_AVERAGE = re.compile(r"\b(?:promedio|media)\b")
_PAIR = re.compile(r"(?<!\d)([0-9]{2,3})\s*(?:/|sobre|con)\s*([0-9]{2,3})(?!\d)")
_READING = re.compile(r"[0-9]{2,3}/[0-9]{2,3}")
_NUMBER_WORDS = {
    **dict(zip(
        "cero uno dos tres cuatro cinco seis siete ocho nueve diez once doce trece catorce quince".split(),
        range(16),
    )),
    **dict(zip("dieciseis diecisiete dieciocho diecinueve".split(), range(16, 20))),
    **dict(zip(
        "veinte treinta cuarenta cincuenta sesenta setenta ochenta noventa".split(),
        range(20, 100, 10),
    )),
    **dict(zip("veintiuno veintidos veintitres veinticuatro veinticinco veintiseis veintisiete veintiocho veintinueve".split(), range(21, 30))),
    "cien": 100, "ciento": 100, "doscientos": 200, "trescientos": 300,
}
_NUMBER_PHRASE = re.compile(
    r"\b(?:" + "|".join(_NUMBER_WORDS) + r")\b"
    r"(?:\s+(?:y\s+)?(?:" + "|".join(_NUMBER_WORDS) + r")\b){0,2}"
)
_CONFIRM = {"si", "confirmo", "confirmar", "si guardala", "guardala", "si confirma"}
_CANCEL = {"no", "cancelar", "cancela", "no la guardes"}
_TIMEZONE = timezone(timedelta(hours=-5), "Ecuador continental")


def _normalize(message: str) -> str:
    return "".join(
        char for char in unicodedata.normalize("NFD", message.casefold())
        if not unicodedata.combining(char)
    ).strip()


def _command(text: str) -> str:
    return " ".join(re.sub(r"[^\w\s]", " ", text).split())


def _normalize_reading(text: str) -> str:
    return _NUMBER_PHRASE.sub(
        lambda match: str(sum(_NUMBER_WORDS[word] for word in match[0].split() if word != "y")),
        text,
    )


def may_handle_pressure(message: str, continuing: bool) -> bool:
    text = _normalize(message)
    return bool(
        (_PRESSURE.search(text) and (_REGISTER.search(text) or _AVERAGE.search(text)))
        or (continuing and (
            _AVERAGE.search(text)
            or _command(text) in _CONFIRM | _CANCEL
            or _PAIR.fullmatch(_normalize_reading(text).rstrip("."))
            or re.fullmatch(r"[0-9]{2,3}", _normalize_reading(text).rstrip("."))
        ))
    )


def pressure_action(message: str, state: str) -> tuple[str, str] | None:
    text = _normalize(message)
    command = _command(text)
    pending = state.startswith("missing:") or _READING.fullmatch(state)
    if pending and command in _CANCEL:
        return "cancel", ""
    if _READING.fullmatch(state) and command in _CONFIRM:
        return "save", state
    if _AVERAGE.search(text) and (_PRESSURE.search(text) or state):
        return "average", ""
    registering = _PRESSURE.search(text) and _REGISTER.search(text)
    if registering and re.search(r"\b(?:no|nunca)\b", text):
        return "cancel", ""
    if registering and re.search(r"\b(?:ayer|anteayer|manana|pasad[oa])\b", text):
        return "date", ""
    text = _normalize_reading(text)
    pairs = list(_PAIR.finditer(text)) if registering else []
    if len(pairs) > 1:
        return "incomplete", ""
    pair = pairs[0] if pairs else _PAIR.fullmatch(text.rstrip("."))
    number_only = re.fullmatch(r"[0-9]{2,3}", text.rstrip("."))
    if not registering and not (pending and (pair or number_only)):
        return None
    if pair:
        return "confirm", f"{int(pair[1])}/{int(pair[2])}"
    numbers = re.findall(r"\b[0-9]{2,3}\b", text)
    first_value = state.removeprefix("missing:")
    if state.startswith("missing:") and first_value and number_only and not registering:
        return "confirm", f"{first_value}/{int(number_only[0])}"
    if registering and len(numbers) == 1:
        return "missing", numbers[0]
    return "incomplete", ""


async def respond_to_pressure(
    action: tuple[str, str], db: AsyncSession, user_id: UUID,
) -> tuple[str, str]:
    operation, value = action
    if operation == "cancel":
        return "Cancelé el registro de presión arterial.", "context"
    if operation == "missing":
        return f"Tengo {value} como primer valor. ¿Cuál fue el segundo?", f"missing:{value}"
    if operation == "incomplete":
        return "Dime una sola lectura con ambos valores, por ejemplo 120 sobre 80.", "missing:"
    if operation == "date":
        return "Por chat puedes registrar una lectura de hoy. Para otra fecha, abre Registros.", "context"
    if operation == "average":
        now = datetime.now(_TIMEZONE)
        monday = (now - timedelta(days=now.weekday())).replace(
            hour=0, minute=0, second=0, microsecond=0
        )
        result = await db.execute(
            select(VitalSign.value).where(
                VitalSign.user_id == user_id,
                VitalSign.type == "blood_pressure",
                VitalSign.unit == "mmHg",
                VitalSign.recorded_at >= monday,
                VitalSign.recorded_at <= now,
            )
        )
        readings = [
            tuple(map(int, reading.split("/")))
            for reading in result.scalars().all()
            if _READING.fullmatch(reading)
        ]
        if not readings:
            return "Aún no tienes lecturas de presión arterial esta semana.", "context"
        systolic, diastolic = map(sum, zip(*readings))
        count = len(readings)
        return (
            f"Desde el lunes, tu promedio de presión fue "
            f"{systolic / count:.1f}/{diastolic / count:.1f} mmHg "
            f"({count} {'lectura' if count == 1 else 'lecturas'}).",
            "context",
        )

    if not _READING.fullmatch(value) or any(int(part) == 0 for part in value.split("/")):
        return "No pude leer ambos valores. Dímelos de nuevo, por ejemplo 120 sobre 80.", "missing:"
    if operation == "confirm":
        return f"¿Confirmas que guarde {value} mmHg en tus Registros? Responde sí o no.", value
    vital = VitalSignCreate(type="blood_pressure", value=value, unit="mmHg")
    db.add(VitalSign(user_id=user_id, **vital.model_dump()))
    return f"Guardé tu presión arterial de {value} mmHg. Puedes verla en Registros.", "context"
