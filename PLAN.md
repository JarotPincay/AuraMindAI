# Plan de implementación

## Publicación del 30 de diciembre de 2026

Integración de los cambios revisados de calendario, voz, medicinas, WhatsApp y QA local. Codex actualiza `mobile/pubspec.yaml` a 1.0.4+7 y registra el resultado en `HANDOFF.md`. Verificar archivos, pruebas, rama remota y salud HTTPS. Publicar en `main` y comprobar la distribución firmada de Firebase en GitHub Actions. Excluir secretos, archivos locales y artefactos. Sin cambios de contratos.

## Objetivo y tarea

Aplicar la fábrica de software a la verificación de T-10, voz de Victoria. Generar y revisar pruebas locales de Python y Dart sin cambiar la aplicación ni sus contratos.

## Archivos exactos y responsables

- Arquitectura e integración (Codex siguiendo las guías locales) — `PLAN.md`, `AGENTS.md`, `HANDOFF.md`.
- Herramientas (Codex) — `.agents/qwen_local.py` y `.agents/mcp_qwen_tester.py`. Conservar la selección de proveedores existente y acotar la salida local a un archivo tras los rechazos de formato.
- Backend (Qwen y revisión de Codex) — `tests/backend/test_qwen_victoria.py` sobre `backend/app/agents/victoria_prompt.py`.
- Flutter (Qwen y revisión de Codex) — `mobile/test/services/qwen_voice_calendar_test.dart` sobre `mobile/lib/services/voice_calendar.dart`.

## Firmas, datos y contratos

`generar_pruebas_qwen(codigo, lenguaje)` devuelve texto para revisar. CLI local con lenguaje, archivo y objetivo. Usar Ollama en loopback. Sin datos reales, cambios de API ni base de datos.

## Orden de implementación y entregas

Revisar guías, generar propuestas con Qwen, inspeccionar imports, aserciones y efectos, ajustar lo necesario, probar y documentar. Conservar los cambios de trabajo existentes.

## Casos borde
1. Una negación no crea un evento.
2. Una hora ambigua requiere aclaración.
3. El asistente no atribuye al modelo un guardado del calendario.

## Comandos de verificación y criterios de aceptación

Desde la raíz ejecutar `python -m pytest tests/backend/test_qwen_victoria.py -q` y `python -m pytest tests/backend -q`. Desde `mobile/` ejecutar `flutter test test/services/qwen_voice_calendar_test.dart`, `flutter analyze` y `flutter test`. Registrar resultados y limitaciones en el HANDOFF.
