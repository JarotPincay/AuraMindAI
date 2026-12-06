# T-03 · Núcleo Backend: Modelos SQLAlchemy, Auth JWT, Endpoints Vitals y Conexión Neon
Fase: 1 (Núcleo Backend) · Depende de: T-02
Responsable código: Gemini-Backend
Responsable pruebas: DeepSeek

## Objetivo
Implementar el núcleo funcional del backend FastAPI:
- Modelos ORM SQLAlchemy asíncronos para las 10 tablas de `db/schema.sql`
- Autenticación JWT (registro, login, middleware de protección)
- Endpoints de signos vitales (GET listado, POST creación) con validación Pydantic
- Health check extendido que verifica conectividad real a Neon
- Inicialización/migración de base de datos al arranque

## Archivos permitidos
> Gemini SOLO puede crear o editar estas rutas exactas:
- `backend/app/models/__init__.py`
- `backend/app/models/user.py`
- `backend/app/models/vital.py`
- `backend/app/models/memory.py`
- `backend/app/models/expense.py`
- `backend/app/models/report.py`
- `backend/app/models/emergency.py`
- `backend/app/models/disaster.py`
- `backend/app/models/conversation.py`
- `backend/app/models/knowledge.py`
- `backend/app/models/audit.py`
- `backend/app/core/security.py`
- `backend/app/core/deps.py`
- `backend/app/api/v1/auth.py`
- `backend/app/api/v1/vitals.py`
- `backend/app/api/v1/health.py`
- `backend/app/db_init.py`
- `backend/app/main.py` (extendido)

## Contratos y Esquemas a respetar
- `contracts/openapi.yaml` (endpoints auth, vitals, health)
- `contracts/schemas_pydantic.py` (validación de entrada)
- `db/schema.sql` (tablas y índices)
- `db/connection.py` (motor asíncrono ya implementado)

## Dependencias permitidas
- `sqlalchemy[asyncio]`, `asyncpg`, `python-jose[cryptography]`, `passlib[bcrypt]`, `python-multipart`

## Criterios de aceptación
- [ ] Modelos SQLAlchemy en `backend/app/models/` mapean exactamente las 10 tablas con tipos correctos (UUID, VECTOR(1536), JSONB, etc.)
- [ ] `backend/app/core/security.py` implementa hash bcrypt, creación/validación JWT (HS256), expiración 7 días
- [ ] `backend/app/api/v1/auth.py` expone `POST /api/v1/auth/register` (201) y `POST /api/v1/auth/login` (200 + token)
- [ ] `backend/app/api/v1/vitals.py` expone `GET /api/v1/vitals` (lista con filtro opcional `type`) y `POST /api/v1/vitals` (201) protegidos con BearerAuth
- [ ] `backend/app/api/v1/health.py` expone `GET /health` extendido con campo `database: {"connected": true, "backend": "neon-postgresql"}`
- [ ] `backend/app/db_init.py` ejecuta `CREATE EXTENSION IF NOT EXISTS vector` y crea tablas si no existen al arranque
- [ ] `backend/app/main.py` integra routers, middleware de auth y evento `startup` para `db_init`
- [ ] Suite de pruebas de DeepSeek valida: registro/login, JWT inválido/expirado, CRUD vitals con auth, health check con DB

## 3 Casos Borde Críticos
1. **Falta de pgvector en Neon:** `db_init.py` debe detectar si la extensión `vector` no está disponible y fallar con mensaje claro antes de intentar crear columnas `VECTOR(1536)`.
2. **Token JWT manipulado:** Middleware de auth debe rechazar tokens con firma inválida, expirados o `sub` inexistente en BD con `401 Unauthorized` y código de error normalizado.
3. **Inserción concurrente de vitales:** Validación Pydantic + constraint BD deben garantizar que formatos inválidos (ej. presión arterial "120" o "normal") devuelvan `422` antes de tocar la base de datos.

## Pruebas requeridas (DeepSeek)
- `tests/backend/test_db_connection.py` (ping real a Neon, tablas existen)
- `tests/backend/test_auth.py` (registro, login, token inválido, token expirado, endpoint protegido sin token)
- `tests/backend/test_vitals.py` (listar vitales, crear válido, crear inválido 422, auth requerido)
- `tests/backend/test_health_extended.py` (health check incluye database.connected=true)

## Fuera de alcance
- Agentes LangGraph (Fase 2).
- Chat endpoint, Reportes, Memoria RAG, Música, SOS.
- UI Móvil o Web.