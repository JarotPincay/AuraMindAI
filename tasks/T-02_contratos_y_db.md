# T-02 · Contratos OpenAPI, Modelos Pydantic y Esquema DDL Neon (PostgreSQL + pgvector)
Fase: 0 (Arquitectura y Contratos) · Depende de: T-01
Responsable contratos y DDL: Claude (Arquitecto)
Responsable implementación código DB: Gemini-Backend
Responsable pruebas: DeepSeek

## Objetivo
Definir los contratos autoritativos de la API (`contracts/openapi.yaml`), los esquemas de validación de datos (`contracts/schemas_pydantic.py`) y el DDL SQL completo para Neon (`db/schema.sql` y migración inicial), habilitando la extensión `pgvector` para memoria a largo plazo y RAG.

## Archivos permitidos
> Gemini y Claude SOLO pueden crear o editar estas rutas exactas:
- `contracts/openapi.yaml`
- `contracts/schemas_pydantic.py`
- `db/schema.sql`
- `db/migrations/001_init.sql`
- `db/connection.py`
- `backend/app/models/`

## Contratos y Esquemas a respetar
- Especificación: `docs/AuraMind AI — Especificación para desarrollo con agentes.md` (Decisiones D-01 a D-10).
- Compatibilidad Neon: Puerto 6543 (pooler), `sslmode=require`, `statement_cache_size=0`.

## Dependencias permitidas
- `sqlalchemy[asyncio]`, `asyncpg`, `pydantic`, `pyyaml`, `pytest`

## Criterios de aceptación
- [ ] `contracts/openapi.yaml` define con precisión los endpoints de Auth, Salud (Vitals), Chat y Reportes Clínicos con códigos de error normalizados (401, 403, 404, 422, 500).
- [ ] `contracts/schemas_pydantic.py` valida tipos estrictos para signos vitales (presión arterial con regex, glucosa numérica, nivel de riesgo psicológico 0 a 3).
- [ ] `db/schema.sql` contiene las 10 tablas base, índices para búsqueda rápida y la extensión `pgvector` (`CREATE EXTENSION IF NOT EXISTS vector;`).
- [ ] `db/connection.py` implementa el motor SQLAlchemy AsyncEngine apuntando al pooler de Neon con reconexión automática ante *cold start*.
- [ ] La suite de pruebas de DeepSeek valida la sintaxis OpenAPI y la conexión asíncrona a Neon.

## 3 Casos Borde Críticos
1. **Incompatibilidad de pgvector:** Si la extensión `vector` no está habilitada en la base de datos de Neon, el script de inicialización debe reportar un error claro antes de intentar crear columnas tipo `vector(1536)`.
2. **Formato inválido de signos vitales:** Si el usuario o el agente extrae una presión arterial con formato no clínico (ej. "normal" o "120"), el validador Pydantic debe rechazarla con error `422 UNPROCESSABLE_ENTITY` y exigir formato `PAS/PAD` (ej. "120/80").
3. **Reactivación de Neon (Cold Start):** La conexión asíncrona debe tolerar la latencia de despertar (1-3 segundos) sin agotar el timeout de FastAPI.

## Pruebas requeridas (DeepSeek)
- `tests/backend/test_contracts.py` (valida sintaxis de `openapi.yaml` y esquemas Pydantic).
- `tests/backend/test_db_connection.py` (valida ping a Neon y existencia de tablas).

## Fuera de alcance
- Lógica de agentes LangGraph (Fase 2).
- Envío de correos o WhatsApp (Fase 3).
- UI Móvil o Web.
