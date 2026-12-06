from typing import Literal, TypedDict

from sqlalchemy.ext.asyncio import AsyncSession


AgentName = Literal["director", "health", "wellness_rag", "music", "emergency"]
MessageRole = Literal["system", "user", "assistant"]


class ChatMessage(TypedDict):
    role: MessageRole
    content: str


class EvidenceCitation(TypedDict):
    source_id: str
    title: str
    url: str
    license: str
    section: str
    pages: str
    pdf_pages: str
    translation_notice: str


class RetrievedEvidence(TypedDict):
    text: str
    citation: EvidenceCitation


class AgentState(TypedDict):
    messages: list[ChatMessage]
    user_name: str | None
    previous_agent: str | None
    agent: AgentName
    reply: str
    evidence: list[EvidenceCitation]
    db: AsyncSession | None
