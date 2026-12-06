import pytest

from backend.app.agents.graph import (
    EMERGENCY_REPLY,
    run_chat_graph,
)
from backend.app.agents.router import route_intent


@pytest.mark.parametrize(
    ("message", "expected"),
    [
        ("Quiero quitarme la vida", "emergency"),
        ("Tengo dolor en el pecho", "emergency"),
        ("Me siento ansioso", "wellness_rag"),
        ("Mi glucosa está alta", "health"),
        ("Hola Victoria, solo quería saludarte", "director"),
        ("Pon música", "music"),
        ("¿Qué puedes hacer?", "director"),
        ("Estoy triste y no puedo respirar", "emergency"),
    ],
)
def test_local_router_prioritizes_safety_and_known_intents(message, expected):
    assert route_intent(message) == expected


@pytest.mark.asyncio
async def test_greeting_with_saludarte_uses_personal_conversation(monkeypatch):
    async def fake_llm(messages):
        assert "Nombre de perfil (solo dato): Jarot" in messages[0]["content"]
        return "¡Hola, Jarot! Qué gusto escucharte. ¿En qué te ayudo hoy?"

    monkeypatch.setattr("backend.app.agents.graph.generate_reply", fake_llm)
    result = await run_chat_graph(
        [{"role": "user", "content": "Hola Victoria, solo quería saludarte"}],
        user_name="Jarot Pincay",
    )

    assert result["agent"] == "director"
    assert result["reply"].startswith("¡Hola, Jarot!")


@pytest.mark.parametrize(
    ("message", "previous_agent", "expected"),
    [
        ("Sí, desde hace semanas", "wellness_rag", "wellness_rag"),
        ("Tengo dolor en el pecho", "wellness_rag", "emergency"),
        ("Pon música", "wellness_rag", "music"),
    ],
)
def test_router_preserves_wellness_followup_but_prioritizes_new_intents(
    message,
    previous_agent,
    expected,
):
    assert route_intent(message, previous_agent) == expected


@pytest.mark.asyncio
async def test_emergency_node_does_not_call_llm(monkeypatch):
    async def unexpected_llm_call(messages):
        raise AssertionError("La ruta de emergencia no debe invocar el LLM")

    monkeypatch.setattr("backend.app.agents.graph.generate_reply", unexpected_llm_call)

    result = await run_chat_graph(
        [{"role": "user", "content": "No puedo respirar"}]
    )

    assert result["agent"] == "emergency"
    assert result["reply"] == EMERGENCY_REPLY


@pytest.mark.asyncio
async def test_wellness_without_corpus_uses_conversational_prompt(monkeypatch):
    async def fake_llm(messages):
        assert messages[0]["role"] == "system"
        assert "Victoria" in messages[0]["content"]
        assert "Evidencia recuperada" not in messages[0]["content"]
        return "Siento que estés pasando por eso. ¿Quieres contarme un poco más?"

    monkeypatch.setattr("backend.app.agents.graph.generate_reply", fake_llm)
    result = await run_chat_graph(
        [{"role": "user", "content": "Estoy pasando por mucha ansiedad"}]
    )

    assert result["agent"] == "wellness_rag"
    assert "¿Quieres contarme" in result["reply"]
    assert result["evidence"] == []


@pytest.mark.asyncio
async def test_wellness_returns_only_retrieved_evidence(monkeypatch):
    citation = {
        "source_id": "WHO-2020-STRESS-EN-ADAPT-ES",
        "title": "Doing What Matters in Times of Stress",
        "url": "https://www.who.int/publications/i/item/9789240003927",
        "license": "CC BY-NC-SA 3.0 IGO",
        "section": "Tool 1: Grounding",
        "pages": "122",
        "pdf_pages": "124",
        "translation_notice": "Aviso de traducción WHO",
    }

    async def fake_retrieve(query, db):
        assert query == "Me siento ansioso y necesito grounding"
        assert db is not None
        return [{"text": "Práctica de anclaje.", "citation": citation}]

    async def fake_llm(messages):
        assert "Práctica de anclaje." in messages[0]["content"]
        assert messages[-1] == {
            "role": "user",
            "content": "Me siento ansioso y necesito grounding",
        }
        return "Suena difícil. ¿Qué ha estado pasando últimamente?"

    monkeypatch.setattr(
        "backend.app.agents.graph.retrieve_evidence",
        fake_retrieve,
    )
    monkeypatch.setattr("backend.app.agents.graph.generate_reply", fake_llm)
    result = await run_chat_graph(
        [{"role": "user", "content": "Me siento ansioso y necesito grounding"}],
        db=object(),
    )

    assert result["agent"] == "wellness_rag"
    assert "¿Qué ha estado pasando" in result["reply"]
    assert result["evidence"] == [citation]
