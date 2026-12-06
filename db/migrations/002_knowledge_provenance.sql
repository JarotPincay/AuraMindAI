-- Migration 002: provenance and local 1024-dimensional embeddings for RAG.
-- Existing knowledge_chunks.embedding VECTOR(1536) is retained unchanged.
-- Apply explicitly to a test database before deploying this application version.

CREATE EXTENSION IF NOT EXISTS "vector";

CREATE TABLE IF NOT EXISTS knowledge_sources (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    source_key VARCHAR(120) UNIQUE NOT NULL,
    title VARCHAR(500) NOT NULL,
    organization VARCHAR(200) NOT NULL,
    author VARCHAR(300) NOT NULL,
    publication_year INTEGER NOT NULL,
    canonical_url TEXT NOT NULL,
    document_url TEXT NOT NULL,
    license VARCHAR(200) NOT NULL,
    license_url TEXT NOT NULL,
    source_language VARCHAR(16) NOT NULL,
    document_sha256 VARCHAR(64) NOT NULL,
    approved_noncommercial BOOLEAN NOT NULL DEFAULT FALSE,
    status VARCHAR(32) NOT NULL,
    translation_notice TEXT NOT NULL,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

ALTER TABLE knowledge_chunks
    ADD COLUMN IF NOT EXISTS source_id UUID
        REFERENCES knowledge_sources(id) ON DELETE RESTRICT,
    ADD COLUMN IF NOT EXISTS chunk_index INTEGER,
    ADD COLUMN IF NOT EXISTS source_section VARCHAR(300),
    ADD COLUMN IF NOT EXISTS source_page_start INTEGER,
    ADD COLUMN IF NOT EXISTS source_page_end INTEGER,
    ADD COLUMN IF NOT EXISTS document_page_start INTEGER,
    ADD COLUMN IF NOT EXISTS document_page_end INTEGER,
    ADD COLUMN IF NOT EXISTS language VARCHAR(16) NOT NULL DEFAULT 'en',
    ADD COLUMN IF NOT EXISTS is_adaptation BOOLEAN NOT NULL DEFAULT FALSE,
    ADD COLUMN IF NOT EXISTS chunk_sha256 VARCHAR(64),
    ADD COLUMN IF NOT EXISTS embedding_model VARCHAR(200),
    ADD COLUMN IF NOT EXISTS embedding_1024 VECTOR(1024);

CREATE UNIQUE INDEX IF NOT EXISTS uq_knowledge_source_chunk
    ON knowledge_chunks(source_id, chunk_index);
