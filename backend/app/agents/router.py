import re
import unicodedata

from backend.app.agents.state import AgentName


def _normalize(text: str) -> str:
    decomposed = unicodedata.normalize("NFD", text.casefold())
    return "".join(character for character in decomposed if unicodedata.category(character) != "Mn")


def _contains_term(text: str, terms: tuple[str, ...]) -> bool:
    return any(
        re.search(rf"\b{re.escape(term)}\b", text)
        for term in terms
    )


def route_intent(message: str, previous_agent: str | None = None) -> AgentName:
    normalized = _normalize(message)

    emergency_terms = (
        "suicid",
        "quitarme la vida",
        "no quiero vivir",
        "hacerme dano",
        "autoles",
        "me quiero morir",
        "emergencia",
        "peligro inmediato",
        "ayuda urgente",
        "auxilio",
        "no puedo respirar",
        "dificultad para respirar",
        "dolor en el pecho",
        "dolor intenso",
        "sangrado abundante",
        "convulsion",
        "perdi el conocimiento",
        "kill myself",
        "end my life",
        "want to die",
        "dont want to live",
        "hurt myself",
        "self harm",
        "immediate danger",
        "need emergency help",
        "cant breathe",
        "difficulty breathing",
        "chest pain",
        "severe bleeding",
        "seizure",
        "passed out",
    )
    if _contains_term(normalized, emergency_terms):
        return "emergency"

    wellness_terms = (
        "ansiedad",
        "ansioso",
        "estres",
        "triste",
        "soledad",
        "depresion",
        "emocional",
        "terapia",
    )
    if _contains_term(normalized, wellness_terms):
        return "wellness_rag"

    health_terms = (
        "presion",
        "glucosa",
        "frecuencia cardiaca",
        "temperatura",
        "peso",
        "sintoma",
        "dolor",
        "medico",
        "salud",
    )
    if _contains_term(normalized, health_terms):
        return "health"

    music_terms = ("musica", "cancion", "reproduce", "spotify", "youtube", "audio")
    if _contains_term(normalized, music_terms):
        return "music"

    if previous_agent == "wellness_rag":
        return "wellness_rag"

    return "director"
