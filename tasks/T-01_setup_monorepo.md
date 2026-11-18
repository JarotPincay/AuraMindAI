# T-01 · Inicialización del Monorepo y Esqueleto Base
Fase: 0 (Arquitectura y Setup) · Depende de: Ninguna
Responsable código: Gemini-Backend / DevOps
Responsable pruebas: DeepSeek

## Objetivo
Configurar la estructura física de carpetas del monorepo, plantillas de entorno seguro (`.env.example`), `.gitignore`, dependencias base de Python para el backend y endpoint mínimo `/health`.

## Archivos permitidos
> Gemini SOLO puede crear o editar estas rutas exactas:
- `.gitignore`
- `.env.example`
- `README.md`
- `backend/requirements.txt`
- `backend/app/__init__.py`
- `backend/app/main.py`
- `contracts/README.md`
- `db/README.md`
- `mocks/README.md`
- `mobile/README.md`
- `web/README.md`

## Contratos y Esquemas a respetar
- Especificación: `docs/AuraMind AI — Especificación para desarrollo con agentes.md`
- Endpoint base: `GET /health` -> 200 `{"status": "ok", "service": "auramind-backend"}`

## Dependencias permitidas
- `fastapi`, `uvicorn[standard]`, `pydantic`, `pydantic-settings`, `pytest`, `httpx`

## Criterios de aceptación
- [ ] La estructura de directorios (`contracts/`, `db/`, `tasks/`, `reports/`, `tests/`, `mocks/`, `backend/`, `mobile/`, `web/`) está creada y contiene sus README identificadores.
- [ ] `.env.example` lista todas las variables necesarias (DB, LiteLLM, JWT, FCM) con valores vacíos o ficticios.
- [ ] `backend/app/main.py` inicia FastAPI y expone `GET /health` retornando HTTP 200.
- [ ] `pytest tests/backend/test_health.py` ejecuta y pasa exitosamente.

## 3 Casos Borde Críticos
1. **Arranque sin variables críticas:** Si falta una variable crítica no opcional en el entorno, el backend debe fallar al inicio (*fail-fast*) indicando el nombre exacto de la variable.
2. **Exposición accidental de secretos:** Verificar que `.gitignore` excluya `.env`, `.pem`, `.key`, bases de datos locales `.db`, y credenciales de Firebase/Google.
3. **Compatibilidad de imports relativos:** Garantizar que el paquete `app` pueda ejecutarse tanto como módulo (`python -m uvicorn app.main:app`) como desde la suite de pytest.

## Pruebas requeridas (DeepSeek)
- `tests/backend/test_health.py` (verificar status code 200 y formato del payload JSON).

## Fuera de alcance
- Conexión real a PostgreSQL (se implementa en T-04).
- Modelos LLM o integración con LangGraph (fases posteriores).
- Código de Flutter o Web.
