from typing import Literal
from uuid import UUID

from pydantic import BaseModel, ConfigDict, Field


class EvidenceCitation(BaseModel):
    source_id: str
    title: str
    url: str
    license: str
    section: str
    pages: str
    pdf_pages: str
    translation_notice: str


class ChatMessageRequest(BaseModel):
    message: str = Field(min_length=1, max_length=4000)
    conversation_id: UUID | None = None
    external_ai_consent: bool = False


class ChatMessageResponse(BaseModel):
    model_config = ConfigDict(from_attributes=True)

    conversation_id: UUID
    active_agent: Literal["director", "health", "wellness_rag", "music", "emergency"]
    reply: str
    evidence: list[EvidenceCitation] = Field(default_factory=list)
