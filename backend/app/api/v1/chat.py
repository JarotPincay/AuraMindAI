import logging
from datetime import datetime, timedelta, timezone
from uuid import UUID

import httpx
from fastapi import APIRouter, Depends, HTTPException, status
from pydantic import BaseModel, Field
from sqlalchemy import desc, select
from sqlalchemy.ext.asyncio import AsyncSession

from db.connection import get_db_session
from backend.app.core.deps import get_current_user
from backend.app.core.config import settings
from backend.app.models.conversation import Conversation, Message
from backend.app.models.user import User
from backend.app.schemas.chat import ChatMessageRequest, ChatMessageResponse
from backend.app.agents.graph import EMERGENCY_REPLY, EMERGENCY_REPLY_EN, run_chat_graph
from backend.app.agents.router import route_intent
from backend.app.agents.victoria_prompt import build_victoria_messages
from backend.app.knowledge.embeddings import KnowledgeEmbeddingError
from backend.app.services.llm_gateway import LLMConfigurationError, LLMRateLimitError

logger = logging.getLogger(__name__)
router = APIRouter(prefix="/chat", tags=["Chat"])

_GEMINI_LIVE_TOKEN_URL = (
    "https://generativelanguage.googleapis.com/v1beta/auth_tokens"
)


class LiveSessionRequest(BaseModel):
    external_audio_consent: bool = False


class LiveSessionResponse(BaseModel):
    access_token: str
    model: str
    system_instruction: str
    expires_at: datetime


class LiveSafetyRequest(BaseModel):
    message: str = Field(min_length=1, max_length=4000)


class LiveSafetyResponse(BaseModel):
    emergency: bool
    reply: str | None = None


class LiveTurnRequest(BaseModel):
    message: str = Field(min_length=1, max_length=4000)
    reply: str = Field(min_length=1, max_length=4000)
    conversation_id: UUID | None = None


class LiveTurnResponse(BaseModel):
    conversation_id: UUID
    emergency: bool
    reply: str


def _isoformat_utc(value: datetime) -> str:
    return value.isoformat().replace("+00:00", "Z")


def _emergency_reply(message: str) -> str:
    lowered = message.casefold()
    english_markers = (
        "kill myself",
        "end my life",
        "want to die",
        "don't want to live",
        "dont want to live",
        "hurt myself",
        "immediate danger",
        "need emergency help",
        "can't breathe",
        "cant breathe",
        "difficulty breathing",
        "chest pain",
        "severe bleeding",
        "seizure",
        "passed out",
    )
    return (
        EMERGENCY_REPLY_EN
        if any(marker in lowered for marker in english_markers)
        else EMERGENCY_REPLY
    )


@router.post("/live-session", response_model=LiveSessionResponse)
async def create_live_session(
    request: LiveSessionRequest,
    current_user: User = Depends(get_current_user),
):
    if not request.external_audio_consent:
        raise HTTPException(
            status_code=status.HTTP_403_FORBIDDEN,
            detail="Se requiere consentimiento para enviar audio a Gemini Live.",
        )
    if not settings.LLM_EXTERNAL_DATA_APPROVED:
        raise HTTPException(
            status_code=status.HTTP_403_FORBIDDEN,
            detail="El procesamiento externo de datos no está habilitado.",
        )
    if not settings.GEMINI_API_KEY:
        raise HTTPException(
            status_code=status.HTTP_503_SERVICE_UNAVAILABLE,
            detail="Gemini Live no está configurado en el backend.",
        )

    now = datetime.now(timezone.utc)
    expires_at = now + timedelta(minutes=20)
    model = settings.GEMINI_LIVE_MODEL.removeprefix("models/")
    system_prompt = build_victoria_messages(
        [],
        [],
        current_user.full_name,
    )[0]["content"]
    system_prompt += (
        "\nResponde en el idioma que use la persona, especialmente español o inglés. "
        "Si cambia de idioma, acompáñala. Mantén las respuestas habladas breves, "
        "cálidas y naturales. No hagas diagnósticos ni prescribas tratamientos. "
        "Ante señales de peligro inmediato, indica con calma que contacte los "
        "servicios de emergencia locales o a una persona de confianza; nunca "
        "afirmes que AuraMind llamó o envió una alerta."
    )
    token_payload = {
        "uses": 1,
        "expireTime": _isoformat_utc(expires_at),
        "newSessionExpireTime": _isoformat_utc(now + timedelta(minutes=1)),
        "bidiGenerateContentSetup": {
            "model": f"models/{model}",
            "generationConfig": {"responseModalities": ["AUDIO"]},
            "systemInstruction": {"parts": [{"text": system_prompt}]},
            "inputAudioTranscription": {},
            "outputAudioTranscription": {},
        },
    }

    try:
        async with httpx.AsyncClient(timeout=12.0) as client:
            response = await client.post(
                _GEMINI_LIVE_TOKEN_URL,
                headers={"x-goog-api-key": settings.GEMINI_API_KEY},
                json=token_payload,
            )
            response.raise_for_status()
            token_data = response.json()
    except httpx.TimeoutException as exc:
        raise HTTPException(
            status_code=status.HTTP_503_SERVICE_UNAVAILABLE,
            detail="Gemini Live tardó demasiado en preparar la sesión.",
        ) from exc
    except httpx.HTTPStatusError as exc:
        logger.warning(
            "Gemini Live token provisioning failed with status %s",
            exc.response.status_code,
        )
        raise HTTPException(
            status_code=status.HTTP_503_SERVICE_UNAVAILABLE,
            detail="Gemini Live no pudo preparar la sesión.",
        ) from exc
    except httpx.RequestError as exc:
        raise HTTPException(
            status_code=status.HTTP_503_SERVICE_UNAVAILABLE,
            detail="No se pudo conectar con Gemini Live.",
        ) from exc
    except ValueError as exc:
        raise HTTPException(
            status_code=status.HTTP_502_BAD_GATEWAY,
            detail="Gemini Live devolvió una respuesta inválida.",
        ) from exc

    access_token = token_data.get("name")
    if not isinstance(access_token, str) or not access_token:
        raise HTTPException(
            status_code=status.HTTP_502_BAD_GATEWAY,
            detail="Gemini Live no devolvió un token de sesión válido.",
        )
    return LiveSessionResponse(
        access_token=access_token,
        model=model,
        system_instruction=system_prompt,
        expires_at=expires_at,
    )


@router.post("/live-safety", response_model=LiveSafetyResponse)
async def check_live_safety(
    request: LiveSafetyRequest,
    current_user: User = Depends(get_current_user),
):
    del current_user
    emergency = route_intent(request.message) == "emergency"
    return LiveSafetyResponse(
        emergency=emergency,
        reply=_emergency_reply(request.message) if emergency else None,
    )


@router.post("/live-turn", response_model=LiveTurnResponse)
async def persist_live_turn(
    request: LiveTurnRequest,
    current_user: User = Depends(get_current_user),
    db: AsyncSession = Depends(get_db_session),
):
    emergency = route_intent(request.message) == "emergency"
    reply = _emergency_reply(request.message) if emergency else request.reply

    conversation = None
    if request.conversation_id is not None:
        result = await db.execute(
            select(Conversation).where(
                Conversation.id == request.conversation_id,
                Conversation.user_id == current_user.id,
            )
        )
        conversation = result.scalar_one_or_none()
        if conversation is None:
            raise HTTPException(
                status_code=status.HTTP_404_NOT_FOUND,
                detail="Conversación no encontrada.",
            )
    else:
        conversation = Conversation(
            user_id=current_user.id,
            active_agent="director",
        )
        db.add(conversation)
        await db.flush()

    conversation.active_agent = (
        "emergency" if emergency else route_intent(request.message)
    )
    conversation.updated_at = datetime.now(timezone.utc)
    db.add_all(
        [
            Message(
                conversation_id=conversation.id,
                sender="user",
                content=request.message,
            ),
            Message(
                conversation_id=conversation.id,
                sender="assistant",
                content=reply,
            ),
        ]
    )
    await db.commit()
    return LiveTurnResponse(
        conversation_id=UUID(str(conversation.id)),
        emergency=emergency,
        reply=reply,
    )


@router.post("", response_model=ChatMessageResponse)
async def chat(
    request: ChatMessageRequest,
    current_user: User = Depends(get_current_user),
    db: AsyncSession = Depends(get_db_session),
):
    if settings.LLM_PROVIDER == "litellm":
        if not settings.LLM_EXTERNAL_DATA_APPROVED:
            raise HTTPException(
                status_code=status.HTTP_503_SERVICE_UNAVAILABLE,
                detail={
                    "code": "external_processing_disabled",
                    "message": (
                        "El procesamiento externo está deshabilitado en el "
                        "backend. El administrador debe revisar la privacidad "
                        "antes de habilitarlo."
                    ),
                },
            )
        if (
            not request.external_ai_consent
            or not current_user.consent_ai_processing
        ):
            raise HTTPException(
                status_code=status.HTTP_403_FORBIDDEN,
                detail={
                    "code": "external_ai_consent_required",
                    "message": (
                        "Se requiere consentimiento explícito para enviar este "
                        "mensaje a Google Gemini."
                    ),
                },
            )

    conversation = None
    if request.conversation_id is not None:
        result = await db.execute(
            select(Conversation).where(
                Conversation.id == request.conversation_id,
                Conversation.user_id == current_user.id,
            )
        )
        conversation = result.scalar_one_or_none()
        if conversation is None:
            raise HTTPException(
                status_code=status.HTTP_404_NOT_FOUND,
                detail="Conversación no encontrada.",
            )
    else:
        conversation = Conversation(
            user_id=current_user.id,
            active_agent="director",
        )
        db.add(conversation)
        await db.flush()

    history_result = await db.execute(
        select(Message)
        .where(Message.conversation_id == conversation.id)
        .order_by(desc(Message.created_at))
        .limit(20)
    )
    history = list(reversed(history_result.scalars().all()))
    messages = [{"role": message.sender, "content": message.content} for message in history]
    messages.append({"role": "user", "content": request.message})

    try:
        graph_result = await run_chat_graph(
            messages,
            db=db,
            previous_agent=conversation.active_agent,
            user_name=current_user.full_name,
        )
    except KnowledgeEmbeddingError as exc:
        raise HTTPException(
            status_code=status.HTTP_503_SERVICE_UNAVAILABLE,
            detail=str(exc),
        ) from exc
    except LLMConfigurationError as exc:
        raise HTTPException(
            status_code=status.HTTP_503_SERVICE_UNAVAILABLE,
            detail=str(exc),
        ) from exc
    except LLMRateLimitError as exc:
        raise HTTPException(
            status_code=status.HTTP_429_TOO_MANY_REQUESTS,
            detail="La cuota temporal de los proveedores LLM está agotada. Intenta más tarde.",
        ) from exc

    reply = graph_result["reply"]
    conversation.active_agent = graph_result["agent"]
    now = datetime.now(timezone.utc)
    conversation.updated_at = now
    db.add_all(
        [
            Message(
                conversation_id=conversation.id,
                sender="user",
                content=request.message,
            ),
            Message(
                conversation_id=conversation.id,
                sender="assistant",
                content=reply,
            ),
        ]
    )
    await db.commit()

    return ChatMessageResponse(
        conversation_id=UUID(str(conversation.id)),
        active_agent=graph_result["agent"],
        reply=reply,
        evidence=graph_result["evidence"],
    )
