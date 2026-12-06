# AuraMind Mobile (Flutter)

Cliente Android/iOS de AuraMind AI. La primera beta de T-07 prioriza autenticación,
chat contra el backend y citas de evidencia RAG. Usa solo cuentas y datos ficticios
de prueba; no ingreses información médica personal.

## Desarrollo Android

Antes de ejecutar o compilar, verifica el toolchain con `flutter doctor`. Si Android SDK Command-line Tools falta, instálalo en Android Studio desde **Tools > SDK Manager > SDK Tools > Android SDK Command-line Tools (latest)** y completa las licencias del SDK.

Con el backend de pruebas ejecutándose localmente:

```powershell
flutter pub get
flutter run --dart-define=API_BASE_URL=http://10.0.2.2:8000
```

`10.0.2.2` apunta al host desde el emulador Android. En un teléfono conectado a la
misma red Wi-Fi, reemplázalo por la dirección LAN del equipo de desarrollo.

Para generar un APK debug local:

```powershell
flutter build apk --debug --dart-define=API_BASE_URL=http://10.0.2.2:8000
```

El archivo resultante queda en `build/app/outputs/flutter-apk/app-debug.apk`.
Conecta un emulador o dispositivo Android para instalarlo y probar el flujo.

Para una beta con API de staging HTTPS:

```powershell
flutter build apk --release --dart-define=API_BASE_URL=https://<api-de-staging>
```

No agregues secretos ni URL de producción al código o a los argumentos guardados
en el repositorio. La beta de auth/chat no completa T-07: el SOS debe implementarse
y probarse offline en un dispositivo real antes del cierre de la tarea.

## Conversación por voz

La conversación Live requiere consentimiento explícito: el audio del micrófono
se transmite a Google Gemini para generar una respuesta hablada. AuraMind no
guarda audio crudo; envía al backend las transcripciones para revisar seguridad
y guardar los turnos de conversación. Usa solo datos ficticios en esta beta.
Configura `GEMINI_API_KEY` localmente en el backend y habilita
`LLM_EXTERNAL_DATA_APPROVED=true` solo si aceptas este procesamiento externo.
La clave permanente nunca debe incluirse en la app; el backend emite un token
efímero para conectar el móvil a Gemini Live.

Android solicita el permiso de micrófono al iniciar la conversación y la app lo
comprueba de nuevo antes de capturar audio. Android o el usuario pueden revocar
el permiso después; la app cerrará la captura y permitirá reintentar o escribir.
La conexión y el micrófono se cierran al cambiar a escritura, salir de la
pantalla o poner la app en segundo plano. El modo dictado de escritura es
independiente: usa el reconocedor local de Android en español y envía el texto
solo cuando el usuario lo envía.

La activación al decir “Victoria” todavía no está disponible: requiere un modelo
real de wake word entrenado, evaluado y empaquetado. Por ahora inicia la
conversación tocando el orb. La pantalla **Calibrar “Victoria”** solo recopila
muestras locales con consentimiento; no entrena ni instala ese modelo. Si se
recopilan muestras, elimínalas al terminar la evaluación. El dictado on-device
requiere Android 12 (API 31+) y un reconocedor local con español instalado.

Para respuestas conversacionales privadas, el backend puede usar Ollama local:

```text
LLM_PROVIDER=ollama
OLLAMA_BASE_URL=http://127.0.0.1:11434
OLLAMA_MODEL=qwen3.5:2b
LLM_EXTERNAL_DATA_APPROVED=false
```

Descarga `qwen3.5:2b` con `ollama pull qwen3.5:2b` en el mismo equipo que ejecuta FastAPI
y mantén el servicio Ollama activo durante la prueba. El backend guarda los mensajes de chat en la base de datos;
hasta completar la revisión de cifrado y retención, no ingreses datos reales de salud.
Si Ollama no responde, AuraMind informa el error y no cambia a Gemini o Groq.
Esto aplica al chat de texto. La conversación de voz Live se conecta a Gemini
por separado y requiere consentimiento y configuración externa habilitada.
