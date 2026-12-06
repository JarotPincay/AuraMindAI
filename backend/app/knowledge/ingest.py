import argparse
import asyncio
import hashlib
from pathlib import Path
from typing import Any

from pydantic import BaseModel, Field, HttpUrl, ValidationError
from sqlalchemy import select

from db.connection import AsyncSessionLocal
from backend.app.core.config import settings
from backend.app.knowledge.embeddings import embed_text
from backend.app.models.knowledge import KnowledgeChunk, KnowledgeSource


DEFAULT_CARDS_PATH = (
    Path(__file__).resolve().parents[3] / "data" / "knowledge" / "who_stress_es.jsonl"
)


class SourceCard(BaseModel):
    title: str
    organization: str
    author: str
    publication_year: int
    canonical_url: HttpUrl
    document_url: HttpUrl
    license: str
    license_url: HttpUrl
    source_language: str
    document_sha256: str = Field(pattern=r"^[a-f0-9]{64}$")
    approved_noncommercial: bool
    status: str
    translation_notice: str


class EvidenceCard(BaseModel):
    evidence_id: str
    source_key: str
    source: SourceCard
    chunk_index: int = Field(ge=1)
    section: str
    source_page_start: int = Field(ge=1)
    source_page_end: int = Field(ge=1)
    document_page_start: int = Field(ge=1)
    document_page_end: int = Field(ge=1)
    language: str
    is_adaptation: bool
    text: str = Field(min_length=1)


def load_cards(path: Path) -> list[EvidenceCard]:
    cards: list[EvidenceCard] = []
    seen_indexes: set[int] = set()
    expected_source: tuple[str, SourceCard] | None = None

    with path.open(encoding="utf-8") as file:
        for line_number, line in enumerate(file, start=1):
            if not line.strip():
                continue
            try:
                card = EvidenceCard.model_validate_json(line)
            except ValidationError as exc:
                raise ValueError(
                    f"Tarjeta inválida en {path}, línea {line_number}: {exc}"
                ) from exc

            if card.source.status != "approved_noncommercial":
                raise ValueError(f"{card.evidence_id}: fuente no aprobada.")
            if not card.source.approved_noncommercial or not card.is_adaptation:
                raise ValueError(
                    f"{card.evidence_id}: falta aprobación no comercial o "
                    "marcado de adaptación."
                )
            if card.source_page_end < card.source_page_start:
                raise ValueError(f"{card.evidence_id}: rango de páginas inválido.")
            if card.document_page_end < card.document_page_start:
                raise ValueError(f"{card.evidence_id}: rango PDF inválido.")
            if card.chunk_index in seen_indexes:
                raise ValueError(f"Índice de fragmento duplicado: {card.chunk_index}.")
            seen_indexes.add(card.chunk_index)

            source_tuple = (card.source_key, card.source)
            if expected_source is None:
                expected_source = source_tuple
            elif expected_source != source_tuple:
                raise ValueError(
                    "El archivo debe contener una sola fuente y metadatos "
                    "idénticos para todas las tarjetas."
                )
            cards.append(card)

    if not cards:
        raise ValueError(f"No se encontraron tarjetas en {path}.")
    return cards


def _source_values(source_key: str, source: SourceCard) -> dict[str, Any]:
    return {
        "source_key": source_key,
        **source.model_dump(mode="json"),
        "canonical_url": str(source.canonical_url),
        "document_url": str(source.document_url),
        "license_url": str(source.license_url),
    }


async def ingest_cards(path: Path = DEFAULT_CARDS_PATH) -> int:
    cards = load_cards(path)
    first = cards[0]
    source_values = _source_values(first.source_key, first.source)

    async with AsyncSessionLocal() as db:
        result = await db.execute(
            select(KnowledgeSource).where(
                KnowledgeSource.source_key == first.source_key
            )
        )
        source = result.scalar_one_or_none()

        if source is None:
            source = KnowledgeSource(**source_values)
            db.add(source)
            await db.flush()
        else:
            changed_fields = [
                field
                for field, value in source_values.items()
                if getattr(source, field) != value
            ]
            if changed_fields:
                raise ValueError(
                    "La fuente existente difiere del registro aprobado en "
                    f"{', '.join(changed_fields)}; registra una nueva versión "
                    "con un source_key distinto."
                )

        for card in cards:
            text = card.text.strip()
            chunk_hash = hashlib.sha256(text.encode("utf-8")).hexdigest()
            result = await db.execute(
                select(KnowledgeChunk).where(
                    KnowledgeChunk.source_id == source.id,
                    KnowledgeChunk.chunk_index == card.chunk_index,
                )
            )
            chunk = result.scalar_one_or_none()
            values = {
                "source_title": source.title,
                "license": source.license,
                "chunk_text": text,
                "source_id": source.id,
                "chunk_index": card.chunk_index,
                "source_section": card.section,
                "source_page_start": card.source_page_start,
                "source_page_end": card.source_page_end,
                "document_page_start": card.document_page_start,
                "document_page_end": card.document_page_end,
                "language": card.language,
                "is_adaptation": card.is_adaptation,
                "chunk_sha256": chunk_hash,
                "embedding_model": settings.RAG_EMBEDDING_MODEL,
            }
            if chunk is None:
                values["embedding_1024"] = embed_text(text)
                db.add(KnowledgeChunk(**values))
            else:
                embedding_needs_refresh = (
                    chunk.chunk_sha256 != chunk_hash
                    or chunk.embedding_model != settings.RAG_EMBEDDING_MODEL
                    or chunk.embedding_1024 is None
                )
                for field, value in values.items():
                    setattr(chunk, field, value)
                if embedding_needs_refresh:
                    chunk.embedding_1024 = embed_text(text)

        await db.commit()
    return len(cards)


async def _main() -> None:
    parser = argparse.ArgumentParser(description="Ingesta local de tarjetas RAG.")
    parser.add_argument("--cards", type=Path, default=DEFAULT_CARDS_PATH)
    args = parser.parse_args()
    count = await ingest_cards(args.cards)
    print(f"Tarjetas ingeridas/actualizadas: {count}")


if __name__ == "__main__":
    asyncio.run(_main())
