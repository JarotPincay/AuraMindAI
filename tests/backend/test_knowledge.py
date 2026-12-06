import json
import hashlib
from pathlib import Path
from types import SimpleNamespace
from uuid import uuid4

import pytest

from backend.app.core.config import settings
from backend.app.knowledge.ingest import (
    DEFAULT_CARDS_PATH,
    _source_values,
    ingest_cards,
    load_cards,
)
from backend.app.knowledge.retrieval import retrieve_evidence
from backend.app.models.knowledge import KnowledgeChunk, KnowledgeSource


class FakeResult:
    def __init__(self, rows=None, value=None):
        self.rows = rows or []
        self.value = value

    def all(self):
        return self.rows

    def scalar_one_or_none(self):
        return self.value


class FakeSession:
    def __init__(self, rows=None, scalar_results=None):
        self.rows = rows
        self.scalar_results = list(scalar_results or [])
        self.added = []
        self.committed = False

    async def execute(self, statement):
        if self.scalar_results:
            return FakeResult(value=self.scalar_results.pop(0))
        return FakeResult(rows=self.rows)

    def add(self, instance):
        self.added.append(instance)

    async def flush(self):
        self.added[0].id = uuid4()

    async def commit(self):
        self.committed = True


class FakeSessionFactory:
    def __init__(self):
        self.session = FakeSession()

    def __call__(self):
        return self

    async def __aenter__(self):
        return self.session

    async def __aexit__(self, exc_type, exc_value, traceback):
        return False


def _row(distance):
    chunk = SimpleNamespace(
        chunk_text="Práctica breve de bienestar.",
        source_page_start=122,
        source_page_end=122,
        document_page_start=124,
        document_page_end=124,
        source_section="Tool 1: Grounding",
    )
    source = SimpleNamespace(
        source_key="WHO-2020-STRESS-EN-ADAPT-ES",
        title="Doing What Matters in Times of Stress",
        canonical_url="https://www.who.int/publications/i/item/9789240003927",
        license="CC BY-NC-SA 3.0 IGO",
        translation_notice="Aviso de traducción WHO",
    )
    return chunk, source, distance


def _existing_source_and_chunk(card):
    source = SimpleNamespace(
        id=uuid4(),
        **_source_values(card.source_key, card.source),
    )
    chunk = SimpleNamespace(
        chunk_text=card.text,
        source_id=source.id,
        chunk_index=card.chunk_index,
        source_section=card.section,
        source_page_start=card.source_page_start,
        source_page_end=card.source_page_end,
        document_page_start=card.document_page_start,
        document_page_end=card.document_page_end,
        language=card.language,
        is_adaptation=card.is_adaptation,
        chunk_sha256=hashlib.sha256(card.text.encode("utf-8")).hexdigest(),
        embedding_model=settings.RAG_EMBEDDING_MODEL,
        embedding_1024=[0.0] * 1024,
    )
    return source, chunk


def test_source_cards_have_approval_and_page_provenance():
    cards = load_cards(DEFAULT_CARDS_PATH)

    assert len(cards) == 7
    assert all(card.source.approved_noncommercial for card in cards)
    assert all(card.is_adaptation for card in cards)
    assert all(card.document_page_start >= card.source_page_start for card in cards)


def test_ingestion_rejects_cards_without_noncommercial_approval(tmp_path: Path):
    card = json.loads(DEFAULT_CARDS_PATH.read_text(encoding="utf-8").splitlines()[0])
    card["source"]["approved_noncommercial"] = False
    cards_path = tmp_path / "unapproved.jsonl"
    cards_path.write_text(json.dumps(card), encoding="utf-8")

    with pytest.raises(ValueError, match="aprobación no comercial"):
        load_cards(cards_path)


@pytest.mark.asyncio
async def test_ingestion_persists_source_provenance_and_local_vectors(monkeypatch):
    session_factory = FakeSessionFactory()
    monkeypatch.setattr(
        "backend.app.knowledge.ingest.AsyncSessionLocal",
        session_factory,
    )
    monkeypatch.setattr(
        "backend.app.knowledge.ingest.embed_text",
        lambda text: [0.0] * 1024,
    )

    count = await ingest_cards(DEFAULT_CARDS_PATH)

    source = next(
        item for item in session_factory.session.added
        if isinstance(item, KnowledgeSource)
    )
    chunks = [
        item for item in session_factory.session.added
        if isinstance(item, KnowledgeChunk)
    ]
    assert count == len(chunks) == 7
    assert source.approved_noncommercial is True
    assert source.document_sha256.startswith("54136859")
    assert all(chunk.source_id == source.id for chunk in chunks)
    assert all(len(chunk.embedding_1024) == 1024 for chunk in chunks)
    assert session_factory.session.committed


@pytest.mark.asyncio
async def test_ingestion_skips_embedding_when_card_is_unchanged(monkeypatch):
    card = load_cards(DEFAULT_CARDS_PATH)[0]
    source, existing_chunk = _existing_source_and_chunk(card)
    session_factory = FakeSessionFactory()
    session_factory.session.scalar_results = [source, existing_chunk]
    monkeypatch.setattr(
        "backend.app.knowledge.ingest.AsyncSessionLocal",
        session_factory,
    )
    monkeypatch.setattr(
        "backend.app.knowledge.ingest.load_cards",
        lambda path: [card],
    )

    def unexpected_embedding(text):
        raise AssertionError("El embedding sin cambios debe reutilizarse")

    monkeypatch.setattr(
        "backend.app.knowledge.ingest.embed_text",
        unexpected_embedding,
    )

    assert await ingest_cards() == 1
    assert len(session_factory.session.added) == 0
    assert session_factory.session.committed


@pytest.mark.asyncio
async def test_ingestion_recomputes_embedding_when_card_text_changes(monkeypatch):
    original_card = load_cards(DEFAULT_CARDS_PATH)[0]
    changed_text = original_card.text + " Sección actualizada."
    card = original_card.model_copy(update={"text": changed_text})
    source, existing_chunk = _existing_source_and_chunk(original_card)
    session_factory = FakeSessionFactory()
    session_factory.session.scalar_results = [source, existing_chunk]
    monkeypatch.setattr(
        "backend.app.knowledge.ingest.AsyncSessionLocal",
        session_factory,
    )
    monkeypatch.setattr(
        "backend.app.knowledge.ingest.load_cards",
        lambda path: [card],
    )
    embedded_texts = []

    def fake_embedding(text):
        embedded_texts.append(text)
        return [0.5] * 1024

    monkeypatch.setattr(
        "backend.app.knowledge.ingest.embed_text",
        fake_embedding,
    )

    assert await ingest_cards() == 1
    assert embedded_texts == [changed_text]
    assert existing_chunk.chunk_sha256 == hashlib.sha256(
        changed_text.encode("utf-8")
    ).hexdigest()
    assert existing_chunk.embedding_1024 == [0.5] * 1024


@pytest.mark.asyncio
async def test_retrieval_returns_citation_for_relevant_source(monkeypatch):
    monkeypatch.setattr(
        "backend.app.knowledge.retrieval.embed_text",
        lambda query: [0.0] * 1024,
    )
    monkeypatch.setattr(settings, "RAG_MIN_SIMILARITY", 0.4)

    evidence = await retrieve_evidence(
        "¿Cómo practico grounding?",
        FakeSession([_row(0.2)]),
    )

    assert evidence[0]["citation"]["source_id"] == "WHO-2020-STRESS-EN-ADAPT-ES"
    assert evidence[0]["citation"]["pages"] == "122"
    assert evidence[0]["citation"]["pdf_pages"] == "124"


@pytest.mark.asyncio
async def test_retrieval_returns_no_evidence_below_similarity_threshold(monkeypatch):
    monkeypatch.setattr(
        "backend.app.knowledge.retrieval.embed_text",
        lambda query: [0.0] * 1024,
    )
    monkeypatch.setattr(settings, "RAG_MIN_SIMILARITY", 0.4)

    evidence = await retrieve_evidence(
        "¿Qué tiempo hará mañana?",
        FakeSession([_row(0.8)]),
    )

    assert evidence == []
