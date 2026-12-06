# T-05 · Diagnóstico del proveedor LLM en ejecución

**Objetivo:** identificar el proceso y proveedor que atienden cada petición sin registrar mensajes ni credenciales.

## Archivos permitidos

- `backend/app/main.py`
- `backend/app/services/llm_gateway.py`
- `tests/backend/test_llm_gateway.py`
- `tasks/T-05_runtime_provider_diagnostics.md`
- `HANDOFF.md`

## Criterios de aceptación

- El log de arranque incluye el PID junto a la configuración segura existente.
- Cada llamada al gateway registra PID y proveedor seleccionado, sin contenido del chat.
- La selección de proveedor tiene una prueba focalizada.
- El comportamiento de mock, Ollama y LiteLLM no cambia.

## Casos borde

1. `mock` sigue siendo el modo local seguro si se configura explícitamente.
2. Ollama funciona sin aprobar procesamiento externo.
3. Errores de proveedor local siguen comunicándose explícitamente; no hay fallback silencioso.
