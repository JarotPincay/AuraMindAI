-- ==============================================================================
-- AuraMind AI - Esquema de Base de Datos PostgreSQL + pgvector (Neon Serverless)
-- ==============================================================================

-- 1. Extensiones necesarias
CREATE EXTENSION IF NOT EXISTS "uuid-ossp";
CREATE EXTENSION IF NOT EXISTS "vector";

-- 2. Tabla de Usuarios y Perfiles
CREATE TABLE IF NOT EXISTS users (
    id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    email TEXT UNIQUE NOT NULL,
    password_hash TEXT NOT NULL,
    full_name TEXT NOT NULL,
    is_active BOOLEAN NOT NULL DEFAULT TRUE,
    role TEXT NOT NULL DEFAULT 'user' CHECK (role IN ('user', 'admin', 'professional')),
    -- Consentimientos legales de salud (Ecuador - LOPDP)
    consent_health_data BOOLEAN NOT NULL DEFAULT FALSE,
    consent_professional_sharing BOOLEAN NOT NULL DEFAULT FALSE,
    consent_ai_processing BOOLEAN NOT NULL DEFAULT FALSE,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

-- 3. Memoria Semántica a Largo Plazo (pgvector)
CREATE TABLE IF NOT EXISTS memories (
    id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    user_id UUID NOT NULL REFERENCES users(id) ON DELETE CASCADE,
    content TEXT NOT NULL,
    embedding VECTOR(1536),
    source TEXT NOT NULL DEFAULT 'conversation', -- 'conversation', 'vital', 'preference'
    category TEXT,                               -- 'preference', 'health_note', 'relationship'
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);
CREATE INDEX IF NOT EXISTS idx_memories_user_id ON memories(user_id);

-- 4. Registros Estructurados de Signos Vitales y Salud
CREATE TABLE IF NOT EXISTS vitals (
    id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    user_id UUID NOT NULL REFERENCES users(id) ON DELETE CASCADE,
    type TEXT NOT NULL CHECK (type IN ('blood_pressure', 'glucose', 'heart_rate', 'weight', 'temperature', 'symptom')),
    value TEXT NOT NULL,                         -- ej: "120/80", "95", "72"
    unit TEXT NOT NULL,                          -- ej: "mmHg", "mg/dL", "bpm", "kg"
    notes TEXT,
    recorded_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);
CREATE INDEX IF NOT EXISTS idx_vitals_user_type_date ON vitals(user_id, type, recorded_at DESC);

-- 5. Registro de Gastos y Finanzas Personales
CREATE TABLE IF NOT EXISTS expenses (
    id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    user_id UUID NOT NULL REFERENCES users(id) ON DELETE CASCADE,
    amount NUMERIC(12, 2) NOT NULL,
    currency VARCHAR(3) NOT NULL DEFAULT 'USD',
    category TEXT NOT NULL DEFAULT 'general',    -- 'alimentos', 'transporte', 'salud', 'ocio'
    description TEXT,
    expense_date DATE NOT NULL DEFAULT CURRENT_DATE,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);
CREATE INDEX IF NOT EXISTS idx_expenses_user_date ON expenses(user_id, expense_date DESC);

-- 6. Reportes Clínicos Cifrados y Enlaces Seguros
CREATE TABLE IF NOT EXISTS reports (
    id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    user_id UUID NOT NULL REFERENCES users(id) ON DELETE CASCADE,
    risk_level INT NOT NULL CHECK (risk_level BETWEEN 0 AND 3), -- 0: Cotidiano, 1: Leve, 2: Derivación, 3: Crisis
    summary_encrypted TEXT NOT NULL,              -- Cifrado con AES-256-GCM
    signed_token TEXT UNIQUE NOT NULL,            -- Token temporal para URL firmada de un solo uso
    expires_at TIMESTAMPTZ NOT NULL,
    access_count INT NOT NULL DEFAULT 0,
    max_access INT NOT NULL DEFAULT 3,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);
CREATE INDEX IF NOT EXISTS idx_reports_token ON reports(signed_token);

-- 7. Contactos de Emergencia (SOS y Desastres)
CREATE TABLE IF NOT EXISTS emergency_contacts (
    id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    user_id UUID NOT NULL REFERENCES users(id) ON DELETE CASCADE,
    name TEXT NOT NULL,
    phone_number TEXT NOT NULL,
    email TEXT,
    relation TEXT,                               -- 'familiar', 'médico', 'amigo'
    is_verified BOOLEAN NOT NULL DEFAULT FALSE,
    opt_in_notifications BOOLEAN NOT NULL DEFAULT TRUE,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);
CREATE INDEX IF NOT EXISTS idx_emergency_contacts_user ON emergency_contacts(user_id);

-- 8. Alertas Oficiales de Desastres Naturales (USGS / GDACS)
CREATE TABLE IF NOT EXISTS disaster_alerts (
    id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    external_id TEXT UNIQUE NOT NULL,            -- ID del feed USGS/GDACS
    source TEXT NOT NULL,                        -- 'USGS', 'GDACS', 'IG-EPN'
    event_type TEXT NOT NULL,                    -- 'earthquake', 'tsunami', 'flood'
    severity TEXT NOT NULL,                      -- 'green', 'orange', 'red' / magnitud
    latitude NUMERIC(9, 6) NOT NULL,
    longitude NUMERIC(9, 6) NOT NULL,
    radius_km NUMERIC(8, 2) NOT NULL DEFAULT 50.0,
    event_time TIMESTAMPTZ NOT NULL,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);
CREATE INDEX IF NOT EXISTS idx_disaster_alerts_time ON disaster_alerts(event_time DESC);

-- 9. Hilos de Conversación y Mensajes del Asistente
CREATE TABLE IF NOT EXISTS conversations (
    id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    user_id UUID NOT NULL REFERENCES users(id) ON DELETE CASCADE,
    active_agent TEXT NOT NULL DEFAULT 'director', -- 'director', 'health', 'wellness_rag', 'music'
    rolling_summary TEXT,                        -- Resumen rodante de contexto
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE TABLE IF NOT EXISTS messages (
    id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    conversation_id UUID NOT NULL REFERENCES conversations(id) ON DELETE CASCADE,
    sender TEXT NOT NULL CHECK (sender IN ('user', 'assistant', 'system')),
    content TEXT NOT NULL,
    tokens_used INT DEFAULT 0,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);
CREATE INDEX IF NOT EXISTS idx_messages_conversation ON messages(conversation_id, created_at ASC);

-- 10. Base de Conocimiento RAG (OMS / Bibliografía con Licencia)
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

CREATE TABLE IF NOT EXISTS knowledge_chunks (
    id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    source_title TEXT NOT NULL,                  -- ej: "Guía OMS Manejo Estrés"
    license TEXT NOT NULL,                       -- ej: "CC BY-NC-SA 3.0 IGO", "Open Access"
    chunk_text TEXT NOT NULL,
    embedding VECTOR(1536),                      -- legado; se conserva en instalaciones previas
    source_id UUID REFERENCES knowledge_sources(id) ON DELETE RESTRICT,
    chunk_index INT,
    source_section VARCHAR(300),
    source_page_start INT,
    source_page_end INT,
    document_page_start INT,
    document_page_end INT,
    language VARCHAR(16) NOT NULL DEFAULT 'en',
    is_adaptation BOOLEAN NOT NULL DEFAULT FALSE,
    chunk_sha256 VARCHAR(64),
    embedding_model VARCHAR(200),
    embedding_1024 VECTOR(1024),
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);
CREATE UNIQUE INDEX IF NOT EXISTS uq_knowledge_source_chunk
    ON knowledge_chunks(source_id, chunk_index);

-- 11. Registro Inmutable de Auditoría Médica y Accesos
CREATE TABLE IF NOT EXISTS audit_log (
    id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
    user_id UUID REFERENCES users(id) ON DELETE SET NULL,
    action TEXT NOT NULL,                        -- 'REPORT_VIEW', 'HEALTH_EXPORT', 'DATA_DELETION'
    details JSONB NOT NULL DEFAULT '{}'::jsonb,
    ip_address TEXT,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);
CREATE INDEX IF NOT EXISTS idx_audit_log_user_time ON audit_log(user_id, created_at DESC);
