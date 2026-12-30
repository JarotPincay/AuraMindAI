# Codex CLI · Integración final y QA

## Fábrica de software

Después de leer el plan y el último HANDOFF, aplica las guías locales según la tarea. Estas rutas son instrucciones del repositorio. Indica qué herramientas o modelos se ejecutaron realmente.

- Arquitectura. Lee `.agents/skills/arquitecto.md` y la tarea en `tasks/`. Si el plan es una plantilla o corresponde a otra tarea, prepara el plan de la tarea actual antes de implementar. Respeta los planes aprobados.
- Backend. Lee `.agents/skills/backend.md` para FastAPI, datos y contratos.
- Frontend. Lee `.agents/skills/diseno_frontend.md.md` para Flutter e interfaz.
- Pruebas. Solicita a Qwen propuestas para cada lenguaje afectado antes de la integración. Desde la raíz usa el Python de `.venv` con Ollama local activo y un modelo instalado (`ollama list`). Ejemplos para T-10:

```powershell
.\.venv\Scripts\python.exe .agents/qwen_local.py python backend/app/agents/victoria_prompt.py "Prueba las instrucciones de calendario de Victoria"
.\.venv\Scripts\python.exe .agents/qwen_local.py dart mobile/lib/services/voice_calendar.dart "Prueba ambigüedad horaria y cancelación"
```

El comando llama a `generar_pruebas_qwen` y solo imprime la propuesta. Adapta archivo y objetivo al plan. Puedes elegir otro modelo instalado con `--modelo`. No incluyas credenciales ni datos personales. Revisa imports, aserciones y efectos antes de incorporar las pruebas. Si Qwen falla, registra el motivo y continúa la verificación disponible. Cierra en `HANDOFF.md` con archivos, modelo, ajustes, comandos, resultados y pendientes.

El entorno de desarrollo verificado usa `mcp==2.3.0`, `groq==1.7.0` y `openai==3.63.0` en `.venv`. Si el servicio local no está activo, inicia `ollama serve` en loopback. El modelo predeterminado del comando es `qwen3:4b` salvo que se indique `QWEN_LOCAL_MODEL` o `--modelo`. Usa un modelo descargado en el equipo.

## Integración

1. Lee primero `PLAN.md` y el último `HANDOFF` de la tarea. Usa el plan aprobado para delimitar archivos, criterios y comandos.
2. Revisa `git status --short` y el diff de los archivos del plan. Usa `rg` con rutas concretas. Excluye dependencias, cachés y builds.
3. Integra solo cambios del plan. Conserva las ediciones existentes y aplica el parche mínimo que resuelva cada fallo.
4. Revisa las pruebas de Qwen antes de ejecutarlas. Empieza por los casos afectados y amplía la verificación cuando el cambio cruce módulos o contratos.
5. Backend desde la raíz. Ejecuta `python -m pytest tests/backend -q`.
6. Flutter desde `mobile/`. Ejecuta `flutter analyze` y `flutter test`.
7. Lee primero el resumen de cada comando. Abre solo los fragmentos de salida necesarios para diagnosticar fallos.
8. Cierra con archivos modificados, comandos ejecutados, resultados y bloqueos. Limita el cierre a 100 palabras.
