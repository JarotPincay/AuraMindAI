from typing import TypedDict

from sqlalchemy import select
from sqlalchemy.ext.asyncio import AsyncSession

from backend.app.core.config import settings
from backend.app.knowledge.embeddings import embed_text
from backend.app.models.knowledge import KnowledgeChunk, KnowledgeSource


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


async def retrieve_evidence(
    query: str,
    db: AsyncSession,
    limit: int = 3,
) -> list[RetrievedEvidence]:
    query_embedding = embed_text(query)
    distance = KnowledgeChunk.embedding_1024.cosine_distance(query_embedding)
    statement = (
        select(KnowledgeChunk, KnowledgeSource, distance.label("distance"))
        .join(KnowledgeSource, KnowledgeChunk.source_id == KnowledgeSource.id)
        .where(
            KnowledgeChunk.embedding_1024.is_not(None),
            KnowledgeChunk.embedding_model == settings.RAG_EMBEDDING_MODEL,
            KnowledgeSource.status == "approved_noncommercial",
            KnowledgeSource.approved_noncommercial.is_(True),
            KnowledgeChunk.language == "es",
        )
        .order_by(distance)
        .limit(limit)
    )
    result = await db.execute(statement)

    evidence: list[RetrievedEvidence] = []
    for chunk, source, cosine_distance in result.all():
        similarity = 1.0 - float(cosine_distance)
        if similarity < settings.RAG_MIN_SIMILARITY:
            break

        page_start = chunk.source_page_start
        page_end = chunk.source_page_end
        pages = str(page_start) if page_start == page_end else f"{page_start}-{page_end}"
        pdf_start = chunk.document_page_start
        pdf_end = chunk.document_page_end
        pdf_pages = str(pdf_start) if pdf_start == pdf_end else f"{pdf_start}-{pdf_end}"
        evidence.append(
            {
                "text": chunk.chunk_text,
                "citation": {
                    "source_id": source.source_key,
                    "title": source.title,
                    "url": source.canonical_url,
                    "license": source.license,
                    "section": chunk.source_section or "Sin sección",
                    "pages": pages,
                    "pdf_pages": pdf_pages,
                    "translation_notice": source.translation_notice,
                },
            }
        )
    return evidence
