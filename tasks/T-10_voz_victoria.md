# T-10 · Voz conversacional con Victoria

**Estado:** La integración de Gemini Live está implementada en backend y Flutter; las pruebas automatizadas focalizadas pasan. Falta validar conexión, audio, permisos y reproducción en un Android real.
**Plataforma inicial:** Android · Flutter · conversación Live al tocar el orb, en primer plano y con consentimiento explícito para enviar audio a Google Gemini.

## Alcance

La app abre en modo voz con un orb animado. Antes de conectarse, solicita consentimiento informado para transmitir audio a Gemini Live. La clave permanente se mantiene en backend y el móvil recibe un token efímero. Android solicita el permiso `RECORD_AUDIO` cuando corresponde y la app lo comprueba antes de iniciar la captura. El usuario o Android pueden revocarlo; la app debe cerrar limpiamente y ofrecer reintento o modo escritura.

Al cambiar de modo, salir de la pantalla o entrar en segundo plano, cerrar el micrófono y la conexión. AuraMind no persiste audio crudo; las transcripciones y respuestas se envían al backend para revisión de seguridad y guardado. Usar solo datos ficticios en esta beta.

En Android, el usuario puede habilitar «Victoria» desde el chat en modo voz. Un modelo Vosk en español detecta la palabra localmente mientras el chat está visible y libera el micrófono antes de iniciar el mismo flujo que el orb. El primer arranque prepara el modelo incluido en el APK. La calibración recopila muestras con consentimiento y no ajusta Vosk. Mantener escritura disponible en todo momento. El dictado en modo escritura utiliza reconocimiento local de Android cuando está disponible.

El chat de texto puede usar Ollama local y no debe cambiar a Gemini/Groq como fallback. La conversación de voz Live es una función separada que usa Gemini, requiere consentimiento externo y solo se habilita con `LLM_EXTERNAL_DATA_APPROVED=true` y `GEMINI_API_KEY` configurada en el backend. Victoria debe responder de forma breve y cálida, en el idioma de la persona, sin presentarse como servicio clínico.

## Archivos permitidos

- Modificar: `.env.example`, `backend/app/main.py`, `backend/app/core/config.py`, `backend/app/agents/router.py`, `backend/app/agents/graph.py`, `backend/app/api/v1/chat.py`, `contracts/openapi.yaml`, `tests/backend/test_chat.py`, `mobile/pubspec.yaml`, `mobile/pubspec.lock`, `mobile/lib/main.dart`, `mobile/lib/data/chat_repository.dart`, `mobile/lib/screens/chat_screen.dart`, `mobile/lib/services/voice_service.dart`, `mobile/README.md`, `HANDOFF.md`, `tasks/T-10_voz_victoria.md`, `mobile/test/widget_test.dart`.
- Crear: `backend/app/agents/victoria_prompt.py`, `mobile/lib/services/gemini_live_service.dart`.
- La pantalla y servicio de calibración local, manifiesto Android y pruebas asociadas ya existen. No se ha creado ni entrenado `victoria.onnx`.

## Firmas / estructuras clave

- `GeminiLiveController.startSession(...)`, `startListening()`, `stopListening()`, `close()`; captura PCM 16 kHz y reproducción PCM 24 kHz.
- `ChatRepository.createLiveSession(...)`, `checkLiveSafety(...)`, `persistLiveTurn(...)`.
- `VoiceService.initialize() -> Future<bool>`, `listen(onFinalTranscript)` para dictado on-device y `speak(text)` para respuestas locales.
- `WakeWordController.start(onWakeWord, onError)`, `stop()`; Android usa el canal local de detección. El usuario habilita la escucha por sesión y Gemini Live recibe audio tras el traspaso.
- `route_intent(message, previous_agent) -> AgentName`.
- `run_chat_graph(messages, db, previous_agent, user_name) -> AgentState`.
- Estado de voz: `idle | listening | speaking | error`.

## Casos borde críticos

1. Consentimiento externo ausente, permiso Android denegado/revocado o Gemini inaccesible: no simular escucha; cerrar captura, mostrar el error y permitir escritura.
2. No reproducir audio de respuesta hasta que la revisión de seguridad de la transcripción pase; si la revisión falla, descartar el audio pendiente y explicar el error.
3. Ante emergencia, detener audio generado y usar respuesta fija localizada, sin delegar la respuesta de seguridad a Gemini. Cerrar micrófono al cambiar de modo o pasar a segundo plano.
