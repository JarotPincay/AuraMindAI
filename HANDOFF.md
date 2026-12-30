# AuraMind AI — Estado del proyecto y handoff

**Actualizado:** 4 de diciembre de 2026  
**Repositorio:** `JarotPincay/AuraMindAI`  
**Rama:** `main`  
**Último commit en la rama:** `f60da5e` — `feat(T-02): contratos openapi, modelos pydantic y esquema ddl neon`

> Este documento registra el estado observado del workspace. No contiene valores de `.env`; nunca copiar credenciales o secretos a documentación ni al repositorio.

## Resumen

AuraMind AI busca ser un asistente personal multiplataforma, con backend FastAPI, PostgreSQL/Neon y `pgvector`, aplicación Flutter y un sitio web para landing y reportes clínicos. El repositorio está en una etapa temprana: hay una base funcional de backend, contratos y un primer grafo de enrutamiento con recuperación local de evidencia; todavía no existe una interfaz de usuario ni agentes especializados completos.

## Agentes y skills del repositorio

- El repo contiene perfiles escritos para Arquitecto (`.agents/skills/arquitecto.md`), Backend (`.agents/skills/backend.md`) y Diseño frontend (`.agents/skills/diseno_frontend.md.md`), además de una especificación de roles Claude/Gemini/DeepSeek en `docs/`.
- Son instrucciones/documentación del proyecto; en esta sesión no se ejecutaron esos agentes con sus identidades ni se activaron como herramientas. Los cambios hasta aquí fueron implementados y probados directamente por el asistente Copilot.
- `.agents/mcp_qwen_tester.py` implementa un tester que envía el código a Groq/Qwen para generar pruebas. No se invocó: compartir el código fuente con un proveedor externo requiere evitarse, en particular con la política de privacidad del proyecto.
- Para continuar, preparar una tarea T-xx con alcance y archivos permitidos, contrastarla con el perfil Arquitecto, implementar conforme al perfil Backend y validar con pruebas locales. Un agente tester local puede revisar criterios sin transmitir código a servicios externos. La tarea T-05 aún no tiene su propio archivo de especificación.

## Estado por tarea

| Tarea | Estado | Evidencia / notas |
|---|---|---|
| T-01 — Monorepo y health check inicial | Completada y confirmada en Git | Commit `2480bcf`; estructura y prueba de health check. |
| T-02 — Contratos y esquema de base de datos | Completada y confirmada en Git | Commit `f60da5e`; OpenAPI, esquemas Pydantic y DDL. |
| T-03 — Núcleo backend | Parcialmente implementada; cambios locales sin commit | Modelos ORM, conexión Neon, inicialización de `pgvector`, auth JWT, vitales y health extendido. La inicialización real de Neon creó las tablas. Faltan pruebas integrales de registro/login, expiración y rechazo de tokens/usuarios inválidos, y validación de tablas/conexión. |
| T-04 — Registros de salud y gastos | Parcialmente implementada; cambios locales sin commit | Vitals ya tiene endpoints GET/POST protegidos. Gastos ahora tiene GET/POST protegidos, filtro por categoría, paginación y validación de montos/moneda. Las pruebas de gastos usan sesión simulada; falta verificación integral del flujo en Neon. |
| T-05 — Gateway LLM y mock local | Prototipo implementado localmente; sin commit | `POST /api/v1/chat` guarda mensajes y usa mock por defecto. LiteLLM tiene fallback ante 429. Envío externo bloqueado salvo habilitación explícita de privacidad. No se hicieron llamadas reales a proveedores. |
| T-06 — Agentes LangGraph y RAG | Migración e ingesta validadas en base Neon de pruebas; recuperación funcional | [T-06_grafo_agentes.md](./tasks/T-06_grafo_agentes.md): siete tarjetas WHO parafraseadas con procedencia y citas; falta evaluación más amplia, no se afirma precisión ≥90%. |
| T-07 — Aplicación Flutter | En progreso: beta Android auth/chat/citas instalada por el usuario en teléfono | [T-07_mobile_flutter.md](./tasks/T-07_mobile_flutter.md): `flutter analyze`, pruebas y build debug pasan. Se autorizó el dispositivo Android por USB; SOS offline sigue siendo requisito para cerrar T-07. |
| T-08 — Web | Pendiente | Landing y visor seguro de reportes. |
| T-09 — Alertas de desastres | Pendiente | Integración de feeds oficiales y simuladores. |
| T-10 — Voz conversacional Victoria | Integración Gemini Live implementada; pruebas automatizadas pasan. Falta validación interactiva en Android y el modelo de wake word | [T-10_voz_victoria.md](./tasks/T-10_voz_victoria.md): orb con consentimiento para audio externo, token efímero, revisión de seguridad, guardado de transcripciones y manejo del permiso Android. |

## Implementación backend local

- `backend/app/main.py` registra auth, vitals, expenses, chat y health.
- `backend/app/models/` contiene los modelos SQLAlchemy para las tablas centrales.
- `backend/app/core/security.py` contiene helpers bcrypt/JWT; `backend/app/core/deps.py` protege rutas con Bearer JWT y comprueba el usuario.
- `backend/app/db_init.py` habilita `pgvector` y crea tablas a partir de metadata ORM al arrancar.
- `db/connection.py` crea el motor asíncrono para Neon con TLS y manejo de errores del health check.
- `backend/app/api/v1/expenses.py` y `backend/app/schemas/expenses.py` implementan el endpoint de gastos.
- `backend/app/api/v1/chat.py` y `backend/app/services/llm_gateway.py` implementan chat con historial reciente, mock local y selección de proveedores vía LiteLLM.
- `backend/app/agents/` implementa un primer grafo LangGraph: enrutamiento determinista a director, health, wellness/RAG, music y emergency. Emergencias evitan llamadas LLM; bienestar puede devolver tarjetas locales citadas o el fallback sin evidencia.
- `docs/rag_sources.md` registra la guía WHO aprobada para uso no comercial, la atribución, el aviso de adaptación, páginas y checksum del PDF original.
- `data/knowledge/who_stress_es.jsonl` contiene siete tarjetas breves parafraseadas del original inglés; se excluyeron las imágenes y el PDF original no está en el repo.
- La migración 002 añade procedencia y `embedding_1024` sin reemplazar los embeddings históricos de `knowledge_chunks`; `memories` conserva `VECTOR(1536)`.
- Corrección de compatibilidad para la migración: la base de pruebas usa PostgreSQL 18 y no tiene `uuid-ossp`; `knowledge_sources` usa la función incorporada `gen_random_uuid()`.
- La migración 002 se aplicó a la base Neon de pruebas confirmada por el usuario: `knowledge_chunks` estaba vacía; quedaron 1 fuente, 7 tarjetas y 7 embeddings de 1024 dimensiones. Se verificó que el embedding legado sigue siendo `vector(1536)`. No se modificó producción.
- `Qwen/Qwen3-Embedding-0.6B` (Apache-2.0, 1024 dimensiones) está aprobado; dependencias y pesos instalados para ejecución local.
- Actualización de esta sesión: dependencias RAG instaladas y modelo descargado/ejecutado en CPU; se confirmó salida de 1024 dimensiones. PyTorch disponible es CPU-only, aunque el sistema detecta una RTX 3050 con 8 GB de VRAM.
- El umbral RAG inicial es 0,4: superó una comprobación exploratoria pequeña (4 consultas pertinentes, 3 no relacionadas y 1 pregunta clínica fuera del alcance). No constituye evaluación representativa.
- Pruebas contra la base de pruebas: recuperación con cita para grounding y búsqueda de apoyo; consulta del clima sin evidencia; ingesta repetida sin duplicados y sin recalcular embeddings sin cambios.
- `mocks/mock_llm.py` ofrece respuesta local determinista; `LLM_PROVIDER=mock` evita tráfico externo y consumo de créditos.
- `LLM_EXTERNAL_DATA_APPROVED=false` bloquea por defecto el envío de conversaciones a proveedores externos. Mantenerlo así hasta validar contractualmente las políticas de retención/entrenamiento y los consentimientos aplicables.
- `contracts/openapi.yaml` documenta auth, vitals, health, expenses y la respuesta de chat con citas RAG.
- `mobile/` ya contiene una beta Flutter parcial para autenticación, chat y citas RAG; `web/` y `src/` siguen sin ser aplicaciones ejecutables completas.
- T-07: Flutter 3.50.1, Android Studio 2026.2.2.11 y Android SDK Platform 36 están disponibles. La beta se ejecutó en un Android 16 conectado por USB. `flutter doctor` ya reconoce el toolchain Android; Visual Studio solo falta para builds desktop de Windows. No se desplegó ningún servicio público; no almacenar credenciales en el APK.
- T-10: conversación Live por toque del orb. El usuario acepta explícitamente que el audio se envíe a Google Gemini; el backend crea un token efímero y el móvil transmite PCM 16 kHz y recibe PCM 24 kHz. AuraMind no guarda audio crudo, pero las transcripciones y respuestas se envían al backend para revisión de seguridad y persistencia en Neon. La app vuelve a comprobar el permiso del micrófono y cierra la sesión al cambiar a escritura o pasar a segundo plano; Android puede revocar permisos y la app no puede impedirlo. Dictado en modo texto sigue usando reconocimiento local. La palabra “Victoria” todavía no activa la app: no existe un modelo real entrenado/evaluado. La calibración solo almacena muestras locales con consentimiento; no se han grabado muestras.
- El modelo local predeterminado para chat de texto es `qwen3.5:2b`; la generación usa `think=false`, un máximo de 160 tokens y un timeout backend de 75 s, inferior al timeout de 80 s del cliente. La conversación de voz Live usa Gemini por separado.
- Privacidad: los mensajes del chat se guardan en la tabla `messages` de Neon sin cifrado de aplicación observado. Aunque el LLM sea local, usar solo datos ficticios hasta resolver cifrado/retención; el modo de reconocimiento Android también puede procesar audio externamente.

## Verificación realizada

Comando usado:

```powershell
.\.venv\Scripts\python.exe -m pytest tests/backend/ -v
```

Resultado observado el 3 de diciembre de 2026: **40 pruebas aprobadas**. Incluyen contratos, health, hash/JWT, validación de vitales, endpoints de gastos/chat con dependencias simuladas, mock local, bloqueo de tráfico externo, fallback simulado ante 429, rutas LangGraph y casos de procedencia/ingesta/recuperación RAG. No se probaron proveedores reales ni se consumieron cuotas Groq/Gemini.

Se ejecutó `Qwen/Qwen3-Embedding-0.6B` localmente en CPU y se confirmó salida de 1024 dimensiones. La migración se aplicó y las tarjetas se ingirieron solo en la base Neon de pruebas que el usuario confirmó explícitamente; la recuperación real devolvió citas con páginas y ninguna evidencia para una consulta ajena.

También se ejecutó `init_database()` contra la base configurada: `pgvector` y las tablas se crearon correctamente tras corregir un índice duplicado. La prueba no equivale a una suite de integración completa de auth/gastos.

Validación de T-07/T-10: desde `mobile/`, `flutter analyze` sin observaciones, pruebas Flutter actualizadas para consentimiento, Live y escritura pasan; `pytest tests/backend/test_chat.py -q` aprobó 5 pruebas de token, consentimiento, seguridad y turnos. La integración Gemini Live aún no se ha validado con credenciales reales ni en un Android conectado. Antes de probar, configurar `GEMINI_API_KEY` solo en el backend y `LLM_EXTERNAL_DATA_APPROVED=true` tras aceptar el envío externo; `RECORD_AUDIO` se solicita/comprueba en el móvil y puede ser revocado por Android.

Validación backend T-10: `pytest tests/backend/test_agent_graph.py tests/backend/test_llm_gateway.py tests/backend/test_chat.py -q` aprobó 22 pruebas. Tres diálogos locales ficticios con `qwen3.5:2b` (saludo, escucha empática y respeto a un límite) respondieron en español, con máximo 17 palabras y cero o una pregunta, sin razonamiento expuesto. Aunque una ejecución anterior se validó con Ollama, el 5 de diciembre la app recibió la respuesta de prueba `mock`; el proveedor del proceso activo no está confirmado. No se leyeron ni modificaron secretos. No se usó información personal ni se ha probado todavía dictado/TTS en el teléfono.

Diagnóstico del 5 de diciembre: Android reportó `RECORD_AUDIO` concedido y `adb reverse` mapeó TCP 8000. Ollama respondió en `127.0.0.1:11434` y listó `qwen3.5:2b`. El único listener de `127.0.0.1:8000` era el proceso Python PID 10124, iniciado el 4 de diciembre a las 19:20; por tanto, el comando de configuración ejecutado el 5 de diciembre no reemplazó el backend activo. El proceso viejo explica la respuesta `mock`; debe detenerse con Ctrl+C en su consola y reiniciarse con las variables de Ollama en esa misma sesión. Se añadió un log de inicio que reporta solo el nombre del proveedor configurado, sin mostrar credenciales.

Algunos comandos de prueba emiten avisos de `pytest-asyncio`, `langsmith` y un `RuntimeWarning` de cancelación async; no impidieron que las pruebas aprobaran y deben revisarse separadamente si persisten.

## Cómo levantar el backend

Desde la raíz, con el entorno virtual y `.env` configurados localmente:

```powershell
.\.venv\Scripts\Activate.ps1
uvicorn backend.app.main:app --reload --port 8000
```

- Documentación interactiva: `http://localhost:8000/docs`
- Estado del servicio y base de datos: `http://localhost:8000/health`

El arranque llama `init_database()`; requiere conectividad y permisos adecuados para `pgvector`/DDL. No pegar la URL de Neon, JWT secret ni otros secretos en chats, issues o archivos versionados.

## Cambios locales y cuidado al retomar

Hay cambios sin commit en `backend/`, `db/`, `contracts/` y `tests/`, además del nuevo `HANDOFF.md`. El último commit sigue siendo T-02. Antes de continuar:

1. Ejecutar `git status --short` y conservar todo el trabajo local existente.
2. No descartar ni sobrescribir cambios previos del usuario.
3. Revisar la consistencia entre `db/schema.sql`, `db/migrations/001_init.sql` y los modelos ORM; `create_all()` no altera tablas preexistentes.
4. Completar pruebas de integración de auth, vitals, expenses y chat con dependencias aisladas o una base de pruebas; no crear cuentas de prueba en producción.
5. Validar políticas de privacidad, consentimiento y configuración de cada proveedor antes de habilitar tráfico externo.
6. Usar los perfiles de agente como guía del proceso; no invocar el MCP tester Groq sin una alternativa que evite enviar código fuera del repo.

## Próximos pasos recomendados

1. Completar T-03/T-04: pruebas de registro/login, token inválido/expirado, usuario inexistente, vitals y gastos; revisar esquema/migración frente a ORM.
2. Completar T-05: validación de proveedor real en un entorno autorizado, límites de gasto, telemetría y revisión de privacidad; no activar llamadas pagadas por defecto.
3. Completar T-06: ampliar la evaluación de consultas pertinentes/no pertinentes y verificar citas antes del despliegue. Mantener el producto en uso no comercial para esta fuente; producción requiere su propio proceso de migración y aprobación explícita.
4. Verificar que el proceso FastAPI que recibe el móvil tenga `LLM_PROVIDER=ollama` y reiniciarlo con esa configuración; no basta con tener API keys. Usar solo texto ficticio con Ollama (`OLLAMA_MODEL=qwen3.5:2b`). Luego capturar muestras únicamente mediante la pantalla de calibración y consentimiento explícito; aún no se han grabado. Procesarlas localmente, evaluar falsos positivos con palabras parecidas, borrar las muestras del teléfono y del equipo al terminar, y empaquetar un modelo solo si supera los criterios. Probar en teléfono la activación, transcripción on-device, TTS y cierre de micrófono al escribir o ir a segundo plano. No usar información personal/de salud mientras los mensajes sigan almacenándose en Neon sin cifrado de aplicación.
5. Completar SOS nativo offline y validarlo en un dispositivo real para cerrar T-07.
6. Construir web (T-08) contra los contratos establecidos.
7. Implementar fuentes y simulador de alertas (T-09).
7. Añadir despliegue, observabilidad y pruebas de extremo a extremo una vez definidos los clientes.

## Diagnóstico de proveedor LLM — 5 de diciembre de 2026

- Se confirmó que `POST /api/v1/chat` llega al backend y persiste el turno, pero la respuesta observada fue la del proveedor `mock`, aunque el log de arranque reportaba `LLM_PROVIDER=ollama`.
- Una prueba local del gateway con `ollama` y `qwen3.5:2b` generó respuesta correctamente. La discrepancia apunta al proceso que atiende la petición, pero aún no está resuelta.
- El log de arranque y cada llamada al gateway registran ahora el PID; el gateway también registra el proveedor seleccionado, sin mensajes ni credenciales. Comparar ambos PID/proveedores tras reiniciar Uvicorn y enviar una sola prueba desde la app.
- Validación: `pytest tests/backend/test_llm_gateway.py tests/backend/test_agent_graph.py tests/backend/test_chat.py -q` — 29 aprobadas.
- Se añadieron al `.env` local las variables no secretas de Ollama y la aprobación externa ya aceptada; se preservó el resto del archivo. Al cargar la configuración sin variables de proceso, se verificó `ollama`, `True`, `http://127.0.0.1:11434`, `qwen3.5:2b` y clave Gemini configurada. El Uvicorn actual conserva su configuración en memoria: detenerlo con Ctrl+C y volver a iniciarlo para que lea `.env`; no hace falta reconstruir el APK.
- Validación local adicional: `pytest tests/backend -q` — 53 aprobadas; desde `mobile/`, Flutter analyze sin problemas y 17 pruebas aprobadas. El SDK está en `C:\src\flutter\bin\flutter.bat`, no en `PATH`.
- Se verificó la configuración JSON de Daytona sin revelar valores. No se usó Daytona para ejecutar el proyecto ni `.agents/mcp_qwen_tester.py`: el tester envía el código recibido a Groq/Qwen. Se ejecutaron las pruebas localmente para no transmitir código ni credenciales.
- Render pudo instalar dependencias, pero el proceso falló al importar `EmailStr` porque faltaba `email-validator`. Se añadió `email-validator>=2.2.0,<3.0.0` a `backend/requirements.txt`; `tests/backend/test_auth.py` aprobó (2) y `backend.app.main` importa correctamente. Falta commit/push y redeploy para verificar el arranque en Render.

## Despliegue de AuraMind en Railway · 9 de diciembre de 2026

**Objetivo.** Usar AuraMind por Wi-Fi o datos móviles con la PC apagada.

- GitHub tiene la versión de voz, música, calendario y registros en `JarotPincay/AuraMindAI`, rama `main`. El último commit subido es `fd0be69`. El `requirements.txt` de raíz contiene las 19 dependencias que Railpack necesita durante su instalación aislada. Se verificó que se puede leer sin la carpeta `backend`, y el último log de Railway ya llegó al arranque de FastAPI.
- El arranque en Railway falla con `socket.gaierror: [Errno -2] Name or service not known` mientras `asyncpg` intenta conectarse. El backend local respondió `ok`, con Neon conectado y el hostname del pooler resolviendo por DNS. Queda corregir y aplicar la variable de Railway. Este diagnóstico no motivó otro push.
- El APK que está instalado apunta a `http://127.0.0.1:8000` mediante USB. El dominio HTTPS de Railway todavía no está verificado.

### Para retomar

1. En **Variables** del servicio y entorno de Railway, verificar `DATABASE_URL` y pegar el valor de la conexión pooled del mismo Neon que funciona localmente. Conservar rama, base y rol. Aplicar los cambios con **Deploy**. Mantener `DATABASE_URL`, `JWT_SECRET` y las claves de proveedores fuera de Git y de los logs.
2. Verificar **Branch** `main`, **Root Directory** vacío o `/`, **Build Command** vacío y **Start Command** `uvicorn backend.app.main:app --host 0.0.0.0 --port $PORT`. Confirmar el arranque y probar `/health` por HTTPS en el dominio del servicio. Esperar `status=ok` y `database.connected=true`.
3. Confirmar el proveedor de chat escrito para Railway. El Ollama local de la PC no estará disponible con la PC apagada. Decidir dónde alojar Ollama o qué proveedor remoto configurar con el consentimiento correspondiente. Verificar también la voz de Gemini Live y la búsqueda de YouTube con las variables del servicio.
4. Desde `mobile/`, compilar el APK firmado de beta con el dominio HTTPS confirmado. Probar con datos móviles y la PC apagada usando una cuenta de prueba y datos ficticios. Revisar inicio de sesión, chat escrito, voz, registros y música.

```powershell
& 'C:\src\flutter\bin\flutter.bat' build apk --release '--dart-define=API_BASE_URL=https://<dominio-de-railway>'
```

## HANDOFF · 2026-12-29 · T-10 · Fábrica de software y QA local

- Codex aplicó las tres guías de `.agents/skills/` y registró el flujo en `AGENTS.md` y `PLAN.md`. No se invocaron Claude ni Gemini como agentes de desarrollo. El alcance de esta entrega fue verificar la implementación existente de voz sin cambiar la aplicación.
- Inicié Ollama en loopback. `.agents/qwen_local.py` invoca directamente `generar_pruebas_qwen` de `.agents/mcp_qwen_tester.py`. Se preservaron las modificaciones previas del tester. Ante respuestas con formato inválido, se añadió un esquema de salida para Ollama, manteniendo las comprobaciones de código. Se verificaron tres casos con un cliente simulado y dos generaciones reales con `qwen3:4b`. No se probaron proveedores remotos ni el transporte MCP.
- Ejecuté `python .agents/qwen_local.py` con `python backend/app/agents/victoria_prompt.py` y `dart mobile/lib/services/voice_calendar.dart` más los objetivos de T-10. La salida se revisó antes de ejecutar. En `tests/backend/test_qwen_victoria.py` se reforzaron los casos de nombres y se agregó el límite de confirmación del calendario. En `mobile/test/services/qwen_voice_calendar_test.dart` se corrigieron imports y constructor y se comprobó que aclarar la hora conserva la fecha sin confirmar.
- Desde la raíz con el Python de `.venv`, `python -m pytest tests/backend/test_qwen_victoria.py -q` pasó 4 casos y `python -m pytest tests/backend -q` pasó 64, con 17 advertencias. Desde `mobile/`, `flutter test test/services/qwen_voice_calendar_test.dart --no-pub` pasó 2 casos, `flutter analyze --no-pub` no encontró problemas y `flutter test --no-pub` pasó 88 casos.
- Pendiente de T-10: conversación hablada real con el Redmi. Esta verificación automatizada no creó citas ni modificó datos de usuarios.

## HANDOFF · 2026-12-30 · AuraMind 1.0.4

- Integración de los cambios de calendario, medicinas, voz, WhatsApp y pruebas locales. Versión en `mobile/pubspec.yaml` 1.0.4+7. GitHub Actions asigna el número de compilación de distribución.
- `python -m pytest tests/backend -q` pasó 64 pruebas con 17 advertencias. En mobile, `flutter analyze --no-pub` sin problemas y `flutter test --no-pub` pasó 88 pruebas. Railway respondió HTTP 200 en /health con la base conectada.
- La publicación en main activa el APK firmado de Firebase App Distribution con la API de producción. Comprobar el resultado en Actions. Una instalación local con firma de depuración puede impedir la actualización directa.
