# T-06 · Orquestación de agentes y base para RAG

**Fase:** 2 · Depende de T-05  
**Estado:** Migración e ingesta validadas en base Neon de pruebas; recuperación funcional

## Objetivo

Introducir LangGraph como orquestador del chat, enrutar intenciones a agentes definidos en contrato y establecer una frontera segura para bienestar/RAG. La primera iteración debe funcionar con mocks locales y no llamar proveedores externos por defecto.

No se afirmará precisión de clasificación ≥90% sin un conjunto de evaluación etiquetado y representativo. No se generarán recomendaciones clínicas sin fuentes autorizadas recuperadas.

## Archivos permitidos

- `backend/requirements.txt`
- `backend/requirements-rag.txt`
- `backend/app/agents/__init__.py`
- `backend/app/agents/state.py`
- `backend/app/agents/router.py`
- `backend/app/agents/graph.py`
- `backend/app/api/v1/chat.py`
- `backend/app/models/knowledge.py`
- `backend/app/schemas/chat.py`
- `backend/app/knowledge/__init__.py`
- `backend/app/knowledge/ingest.py`
- `backend/app/knowledge/embeddings.py`
- `backend/app/knowledge/retrieval.py`
- `db/schema.sql`
- `db/migrations/002_knowledge_provenance.sql`
- `docs/rag_sources.md`
- `data/knowledge/who_stress_es.jsonl`
- `backend/app/core/config.py`
- `.env.example`
- `HANDOFF.md`
- `tests/backend/test_knowledge.py`
- `tests/backend/test_agent_graph.py`
- `tests/backend/test_chat.py`
- `contracts/openapi.yaml` (solo cambios contractuales aprobados)

## Interfaces propuestas

- `route_intent(message: str) -> AgentName`: clasificación local, determinista y revisable; prioridad de seguridad para emergencias.
- `build_chat_graph() -> CompiledStateGraph`: compila router y nodos de respuesta.
- `run_chat_graph(messages: list[ChatMessage], db: AsyncSession | None) -> AgentState`: ejecuta el grafo con el historial acotado y la sesión de base de datos.

## Criterios de aceptación

- Grafo compilable y conectado a `POST /api/v1/chat`.
- Uso de agentes compatible con los valores de `active_agent` del contrato.
- Modo de prueba local sin llamadas de red ni consumo de cuota.
- Ruta de bienestar no presenta consejos clínicos cuando no hay fuentes autorizadas.
- Las respuestas fundamentadas adjuntan citas verificables con fuente, URL, sección y páginas.
- La ingesta usa embeddings locales de 1024 dimensiones y no transmite consultas ni tarjetas a servicios externos.
- Pruebas locales cubren rutas, fallbacks y límites de privacidad.

## Casos borde críticos

1. Lenguaje de crisis/emergencia: ruta prioritaria, respuesta segura y sin esperar al LLM.
2. Consulta de bienestar sin evidencia RAG: indicar que no hay fuentes, sin completar con recomendaciones inventadas.
3. Mensaje ambiguo o con intenciones mixtas: ruta director segura; nunca emitir un agente fuera del contrato.

## Decisiones aprobadas

- Enrutamiento determinista local en la primera versión.
- La guía WHO se aprobó para uso no comercial; las tarjetas son paráfrasis en español del original inglés, con atribución y aviso requerido.
- Se excluyó el material visual y no se copió el PDF al repositorio.
- Embeddings locales `Qwen3-Embedding-0.6B`, dimensión 1024, aprobados. `memories.embedding` conserva sus 1536 dimensiones.
- El tester MCP Groq/Qwen no se usa con código del repositorio ni con datos privados; las pruebas se ejecutan localmente.

## Pendientes

- Ampliar la evaluación de consultas pertinentes, no relacionadas y clínicas; el conjunto actual es exploratorio y no representativo.
- Repetir migración/ingesta solo mediante el proceso aprobado para cada entorno; no dirigir migraciones de prueba a producción.
- Confirmar que el uso del producto continúa siendo no comercial; esta aprobación no cubre explotación comercial.

## Alcance validado y límites

- Se verificó la compilación/ejecución del grafo con rutas locales y el endpoint de chat simulado.
- Los términos del router son heurísticas, no una evaluación clínica ni una clasificación con precisión demostrada.
- La migración 002 se aplicó en la base Neon de pruebas confirmada. Antes de migrar, `knowledge_chunks` estaba vacía; la columna previa `embedding VECTOR(1536)` se conservó y `embedding_1024 VECTOR(1024)` quedó verificada.
- Se ingirió una fuente aprobada y siete tarjetas con embeddings locales; se verificaron páginas, aviso de traducción y ausencia de caracteres de reemplazo.
- Una consulta de grounding y otra de búsqueda de ayuda recuperaron evidencia citada; una consulta del clima devolvió cero evidencia. Son casos de humo, no evaluación representativa.
- La ingesta repetida conserva una fuente y siete chunks y reutiliza embeddings sin recomputarlos cuando no cambia el texto ni el modelo.
- El umbral inicial de similitud es provisional y requiere evaluación con consultas pertinentes y no pertinentes antes de tomarlo como calibrado.
