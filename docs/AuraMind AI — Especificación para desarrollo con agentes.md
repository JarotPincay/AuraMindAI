# AuraMind AI — Especificación para desarrollo con agentes

Noviembre 2026 · Propuesta y Metodología Multi-Agente v2

---

## 1. Resumen, alcance y decisiones cerradas (D-xx)

AuraMind AI es un asistente personal inteligente multiplataforma que unifica registro en lenguaje natural (salud y finanzas), acompañamiento emocional básico con derivación clínica, música contextual y un protocolo de emergencia SOS totalmente independiente de la IA.

Las siguientes decisiones resuelven las ambigüedades técnicas y legales. **Gemini** y **DeepSeek** las acatan sin reinterpretación; solo **Claude** (arquitecto) puede proponer modificaciones.

| ID | Tema | Decisión Cerrada | Motivo |
| :--- | :--- | :--- | :--- |
| **D-01** | **Móvil vs. Web** | La app móvil en Flutter es el cliente principal (voz, sensores, GPS, SOS nativo y chat). La **Web** se limita a: 1) Landing informativa y 2) **Visor seguro de reportes clínicos** mediante URL firmada de un solo uso. | La web no garantiza acceso offline a sensores ni SMS nativo para SOS. |
| **D-02** | **Independencia del SOS** | El botón SOS y la detección por voz offline ("Victoria") se ejecutan exclusivamente en el hardware del teléfono (Android/iOS). No dependen de FastAPI, ni de internet, ni de ningún LLM. | Garantía de vida ante corte de red o suspensión del backend. |
| **D-03** | **Privacidad Médica (Ecuador)** | Datos clínicos, vitales y de salud mental se cifran en reposo (AES-256-GCM). Jamás se envían a APIs abiertas ni a modelos con retención para reentrenamiento. | Cumplimiento estricto de la Ley Orgánica de Protección de Datos Personales de Ecuador. |
| **D-04** | **Gateway LLM Resiliente** | Todo consumo de IA pasa por LiteLLM en el backend, administrando cuotas gratuitas (Groq / Gemini Flash) con fallback ante error `429` y circuit-breaker. | Costo cero en desarrollo sin colapsar las peticiones del usuario. |
| **D-05** | **RAG Acotado y Licenciado** | El Agente de Bienestar solo responde en base a bibliografía de acceso abierto (OMS, guías validadas) debidamente vectorizada en `knowledge_chunks`. Si no hay evidencia, no inventa consejos. | Mitigación legal por derechos de autor y responsabilidad clínica. |
| **D-06** | **Mensajería Externa Fremium** | Los reportes clínicos se envían preferentemente por Correo (enlace seguro con token temporal) y Telegram. WhatsApp Cloud API opera con un cupo estricto de créditos y reserva obligatoria para SOS. | Meta cobra plantillas fuera de la ventana de 24 h. |
| **D-07** | **Aislamiento de Streaming de Música** | La extracción con `youtube_explode` y `ytmusicapi` se aísla detrás de una interfaz con *Feature Flag*, teniendo como respaldo automático el reproductor oficial (`youtube_player_flutter`). | Riesgo de cambio de políticas o rotura de APIs no oficiales. |
| **D-08** | **Memoria en 3 Capas** | 1) Corto plazo: buffer rodante en PostgreSQL. 2) Largo plazo: embeddings en `pgvector`. 3) Estructurada: tablas relacionales SQL validadas con Pydantic. | Evita el "efecto Alexa" (pérdida de coherencia) sin inflar el contexto de tokens. |
| **D-09** | **Neon para Base de Datos** | PostgreSQL serverless con extensión `pgvector` en Neon. Uso estricto del endpoint de *connection pooling* (`-pooler`), `sslmode=require` y timeout tolerante a reactivación. | Neon escala a cero por inactividad; el pooling previene agotamiento de conexiones en capa gratuita. |
| **D-10** | **Render para Web y Despliegue** | Despliegue de la versión web y backend en Render Free Tier. Mitigación obligatoria de *cold-start* (~50s) con pantallas de carga amigables en clientes. | Render suspende servicios tras 15 minutos sin tráfico entrante. |

---

## 2. Roles de agentes y reglas de orquestación

| Agente | Rol | Recibe | Entrega | Puede modificar | Prohibido |
| :--- | :--- | :--- | :--- | :--- | :--- |
| **Claude** | Arquitecto y Revisor | Requerimientos, propuestas y reportes de prueba | Contratos (`contracts/`), DDL (`db/`), Tareas (`tasks/T-xx.md`), auditorías | `contracts/`, `db/`, `docs/`, `tasks/` | Escribir código de aplicación |
| **Gemini** | Programador (Backend, Mobile, Web, AI) | Tarea `T-xx.md` y contratos citados | Código fuente ejecutable | Solo los archivos declarados en "Archivos permitidos" de la tarea | Cambiar contratos o relajar esquemas |
| **DeepSeek** | Tester (vía Groq/Local) | Criterios de aceptación de la tarea | Pruebas en `tests/`, mocks en `mocks/` y `reports/T-xx.md` | `tests/`, `mocks/`, `reports/` | Tocar código de producción o relajar tests |

### Reglas Fijas
1. **El contrato manda:** Toda discrepancia se resuelve a favor de `contracts/openapi.yaml` y `db/schema.sql`.
2. **TDD estricto:** DeepSeek escribe primero las pruebas (deben fallar en rojo); Gemini programa hasta ponerlas en verde.
3. **Mocks locales obligatorios:** El 95% de las pruebas se corren contra simuladores locales (`mocks/`) para no consumir cuotas ni generar costos.
4. **Cierre de turno (`HANDOFF`):** Todo agente finaliza reportando estado, archivos tocados, comandos probados y alertas.

---

## 3. Estructura del repositorio (Monorepo)

```text
auramind/
├── contracts/          # Claude: openapi.yaml, schemas_pydantic.py
├── db/                 # Claude: schema.sql y migrations/
├── docs/               # Claude: decisiones, estados del agente, RAG
├── tasks/              # Claude: T-01.md, T-02.md...
├── reports/            # DeepSeek: reportes T-01.md...
├── tests/              # DeepSeek: unit/, integration/, ai_evals/
├── mocks/              # DeepSeek: simulador WhatsApp, mock LLM, mock USGS
├── backend/            # Gemini-Backend & Gemini-AI (FastAPI + LangGraph)
├── mobile/             # Gemini-Mobile (Flutter 3 / Dart)
├── web/                # Gemini-Web (Visor seguro de reportes clínicos)
└── .env.example
```

---

## 4. Modelo de datos relacional (`db/schema.sql`)

El esquema central en PostgreSQL + pgvector consta de 10 tablas fundamentales:

1. `users`: Cuenta, perfil, preferencias y consentimientos de tratamiento de datos.
2. `memories`: Fragmentos de memoria a largo plazo con vector embedding (`vector(1536)`).
3. `vitals`: Registros estructurados de salud (presión, glucosa, peso, frecuencia cardíaca).
4. `expenses`: Registros financieros estructurados extraídos de lenguaje natural.
5. `reports`: Reportes clínicos PDF cifrados con tokens de acceso temporal y registro de accesos.
6. `emergency_contacts`: Contactos verificados para alerta de pánico y catástrofes.
7. `disaster_alerts`: Eventos sísmicos/climáticos normalizados de USGS y GDACS.
8. `conversations` y `messages`: Hilo de chat y estados del agente de LangGraph.
9. `knowledge_chunks`: Base de conocimiento RAG (OMS, guías de salud mental con licencia).
10. `audit_log`: Registro inmutable de acceso a datos médicos y derivaciones.

---

## 5. Matriz de Puertas de Control (Gates)

* **G0 (Arquitectura):** Contratos OpenAPI, DDL SQL y Decisions aprobadas.
* **G1 (Núcleo Backend):** FastAPI arranca, se conecta a base de datos y pasa pruebas con Gateway mockeado.
* **G2 (Agentes LangGraph):** Router clasifica intenciones con precisión ≥ 90% y el agente psicológico evalúa riesgos (niveles 0 a 3).
* **G3 (Móvil y SOS):** App Flutter ejecuta SOS offline nativo (GPS/SMS) y chat con backend.
* **G4 (Web y Reportes):** Visor web valida enlace firmado y despliega reporte cifrado de un solo uso.
* **G5 (Integración y Entrega):** Simulación completa de emergencia y release de APK funcional.
