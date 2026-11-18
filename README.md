# AuraMind AI

Plataforma inteligente multi-agente con app móvil (Flutter), visor web de reportes clínicos y backend en FastAPI + LangGraph + Neon PostgreSQL.

## Estructura del Proyecto

- `backend/`: API REST, orquestador LangGraph, pasarela LiteLLM y servicios en Python.
- `mobile/`: Aplicación móvil Flutter (Android/iOS) con SOS nativo independiente.
- `web/`: Visor seguro de reportes clínicos y landing page desplegados en Render.
- `contracts/`: Especificaciones OpenAPI y esquemas de validación Pydantic/Dart.
- `db/`: Esquemas DDL SQL y migraciones para Neon PostgreSQL + pgvector.
- `mocks/`: Simuladores locales para testing automatizado (WhatsApp, sismos, LLM).
- `tasks/`: Especificaciones operativas de trabajo por agente (TDD).
- `reports/`: Resultados y bitácora de ejecución de pruebas emitidos por DeepSeek.
