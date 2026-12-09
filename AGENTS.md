# Codex CLI · Integración final y QA

1. Lee primero `PLAN.md` y el último `HANDOFF` de la tarea. Usa el plan aprobado para delimitar archivos, criterios y comandos.
2. Revisa `git status --short` y el diff de los archivos del plan. Usa `rg` con rutas concretas. Excluye dependencias, cachés y builds.
3. Integra solo cambios del plan. Conserva las ediciones existentes y aplica el parche mínimo que resuelva cada fallo.
4. Revisa las pruebas de Qwen antes de ejecutarlas. Empieza por los casos afectados y amplía la verificación cuando el cambio cruce módulos o contratos.
5. Backend desde la raíz. Ejecuta `python -m pytest tests/backend -q`.
6. Flutter desde `mobile/`. Ejecuta `flutter analyze` y `flutter test`.
7. Lee primero el resumen de cada comando. Abre solo los fragmentos de salida necesarios para diagnosticar fallos.
8. Cierra con archivos modificados, comandos ejecutados, resultados y bloqueos. Limita el cierre a 100 palabras.
