from langgraph.graph import END, START, StateGraph
from langgraph.graph.state import CompiledStateGraph
from sqlalchemy.ext.asyncio import AsyncSession

from backend.app.agents.router import route_intent
from backend.app.agents.state import AgentName, AgentState, ChatMessage, EvidenceCitation
from backend.app.agents.victoria_prompt import build_victoria_messages
from backend.app.knowledge.retrieval import retrieve_evidence
from backend.app.services.llm_gateway import generate_reply


EMERGENCY_REPLY = (
    "Detecté lenguaje que puede indicar una emergencia. Si tú o alguien está en peligro "
    "inmediato, contacta al servicio de emergencias de tu zona o a una persona de confianza. "
    "AuraMind no ha enviado una alerta ni puede reemplazar ayuda profesional."
)
EMERGENCY_REPLY_EN = (
    "I heard something that may signal an emergency. If you or someone else is in "
    "immediate danger, contact your local emergency services or a trusted person now. "
    "AuraMind has not sent an alert and cannot replace professional help."
)
HEALTH_REPLY = (
    "Este módulo aún no ofrece interpretación clínica. Puedo ayudarte a registrar el dato "
    "o preparar preguntas para un profesional. Si los síntomas son graves o empeoran, "
    "busca atención urgente."
)
MUSIC_UNAVAILABLE_REPLY = "El módulo de música todavía no está habilitado."


async def _route_node(state: AgentState) -> dict[str, AgentName]:
    latest_user_message = next(
        message["content"]
        for message in reversed(state["messages"])
        if message["role"] == "user"
    )
    return {
        "agent": route_intent(latest_user_message, state["previous_agent"])
    }


async def _director_node(state: AgentState) -> dict[str, str]:
    return {
        "reply": await generate_reply(
            build_victoria_messages(state["messages"], [], state["user_name"])
        )
    }


async def _health_node(state: AgentState) -> dict[str, str]:
    return {"reply": HEALTH_REPLY}


async def _wellness_node(state: AgentState) -> dict[str, object]:
    query = next(
        message["content"]
        for message in reversed(state["messages"])
        if message["role"] == "user"
    )
    results = (
        await retrieve_evidence(query, state["db"])
        if state["db"] is not None
        else []
    )
    citations: list[EvidenceCitation] = [item["citation"] for item in results]
    return {
        "reply": await generate_reply(
            build_victoria_messages(
                state["messages"],
                results,
                state["user_name"],
            )
        ),
        "evidence": citations,
    }


async def _music_node(state: AgentState) -> dict[str, str]:
    return {"reply": MUSIC_UNAVAILABLE_REPLY}


async def _emergency_node(state: AgentState) -> dict[str, str]:
    return {"reply": EMERGENCY_REPLY}


def build_chat_graph() -> CompiledStateGraph:
    graph = StateGraph(AgentState)
    graph.add_node("router", _route_node)
    graph.add_node("director", _director_node)
    graph.add_node("health", _health_node)
    graph.add_node("wellness_rag", _wellness_node)
    graph.add_node("music", _music_node)
    graph.add_node("emergency", _emergency_node)
    graph.add_edge(START, "router")
    graph.add_conditional_edges(
        "router",
        lambda state: state["agent"],
        {
            "director": "director",
            "health": "health",
            "wellness_rag": "wellness_rag",
            "music": "music",
            "emergency": "emergency",
        },
    )
    for node in ("director", "health", "wellness_rag", "music", "emergency"):
        graph.add_edge(node, END)
    return graph.compile()


chat_graph = build_chat_graph()


async def run_chat_graph(
    messages: list[ChatMessage],
    db: AsyncSession | None = None,
    previous_agent: str | None = None,
    user_name: str | None = None,
) -> AgentState:
    if not any(message.get("role") == "user" for message in messages):
        raise ValueError("El historial requiere al menos un mensaje del usuario.")
    return await chat_graph.ainvoke(
        {
            "messages": messages,
            "user_name": user_name,
            "previous_agent": previous_agent,
            "agent": "director",
            "reply": "",
            "evidence": [],
            "db": db,
        }
    )
