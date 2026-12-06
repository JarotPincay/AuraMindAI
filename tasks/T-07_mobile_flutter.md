# T-07 · Aplicación móvil Flutter

**Fase:** 3 · Depende de T-05 y T-06  
**Estado:** En progreso · primera entrega Android (auth, chat y citas RAG)

## Estado de implementación y herramienta Android

- Cliente Flutter de autenticación, chat y citas RAG implementado.
- Flutter 3.50.1 / Dart 3.14.0; `flutter analyze` y las 6 pruebas de `mobile/test/` pasan.
- Android Studio 2026.2.2.11 y Android SDK Platform 36 están instalados. `flutter build apk --debug --dart-define=API_BASE_URL=http://10.0.2.2:8000` terminó correctamente y generó `mobile/build/app/outputs/flutter-apk/app-debug.apk`.
- `flutter doctor` aún reporta que falta `Android SDK Command-line Tools` y que el estado general de licencias es desconocido; Android Studio SDK Manager puede completar esos componentes para ADB/emuladores.
- No hay emulador ni dispositivo Android conectado. Instalar el APK en un dispositivo o configurar un emulador será el siguiente paso de prueba visual.
- No se ha desplegado backend público; la primera prueba debe usar el backend y la base de pruebas.

## Decisión de entrega temprana

Generar un APK de pruebas interno en cuanto el cliente Android pueda iniciar sesión, conversar con el backend de pruebas y mostrar las citas del RAG. El primer APK no representa el cierre de T-07. El SOS offline, permisos y pruebas en dispositivos son un requisito posterior obligatorio antes de completar la tarea.

## Archivos permitidos para la primera entrega

- `mobile/pubspec.yaml`
- `mobile/pubspec.lock`
- `mobile/analysis_options.yaml`
- `mobile/lib/main.dart`
- `mobile/lib/config/app_config.dart`
- `mobile/lib/data/api_client.dart`
- `mobile/lib/data/auth_repository.dart`
- `mobile/lib/data/chat_repository.dart`
- `mobile/lib/models/evidence_citation.dart`
- `mobile/lib/screens/auth_screen.dart`
- `mobile/lib/screens/chat_screen.dart`
- `mobile/lib/widgets/citation_card.dart`
- `mobile/test/data/api_client_test.dart`
- `mobile/test/models/evidence_citation_test.dart`
- `mobile/test/widget_test.dart`
- `mobile/android/app/src/debug/AndroidManifest.xml`
- `mobile/android/app/src/main/AndroidManifest.xml`
- `mobile/README.md`
- `tasks/T-07_mobile_flutter.md`
- `HANDOFF.md`

La creación inicial con `flutter create` puede generar únicamente los archivos base de proyecto Android requeridos por el SDK; no implementar lógica nativa de SOS en esta fase.

## Contrato de cliente

- Base de API configurable por `--dart-define=API_BASE_URL=...`; valor de desarrollo para emulador Android: `http://10.0.2.2:8000`.
- Registro: `POST /api/v1/auth/register`; inicio de sesión: `POST /api/v1/auth/login`.
- Chat autenticado: `POST /api/v1/chat`, enviando `conversation_id` en turnos posteriores.
- Persistir JWT únicamente con almacenamiento seguro del dispositivo; logout elimina el token local.
- Mostrar citas recibidas (`title`, URL, licencia, sección, páginas impresa/PDF y aviso de traducción); no crear citas en el cliente.
- HTTP sin TLS solo se permite para builds debug de desarrollo. Staging y release usan HTTPS.
- No solicitar ni incluir datos reales de salud en esta beta; usar una cuenta de prueba y datos ficticios.

## Criterios de aceptación para el APK inicial

- Registro/login y chat funcionan contra el backend de pruebas sin secretos embebidos.
- Sesión queda persistida de forma segura; errores de red, credenciales y 429/503 se comunican claramente.
- El cliente tolera cold start del backend; la interfaz muestra espera y permite reintentar sin duplicar mensajes.
- Respuestas RAG representan páginas y aviso de adaptación recibidos del API.
- `flutter analyze` y `flutter test` pasan; build Android debug genera APK instalable.
- La URL de API y los permisos de tráfico claro no quedan habilitados para release.

## Alcance posterior obligatorio para cerrar T-07

- Botón SOS y escucha de palabra de activación en hardware Android/iOS, completamente independientes de red/backend/LLM.
- Permisos, geolocalización, flujo de confirmación, pruebas offline y medidas contra activación accidental.
- Pruebas de instalación y ejecución en dispositivo real; las pruebas del emulador no sustituyen esta verificación.

## Casos borde

1. Sin red, timeout o cold start: conservar el borrador, informar el estado y evitar duplicar el turno al reintentar.
2. Token vencido/rechazado: limpiar la sesión local y volver al inicio de sesión sin exponer el JWT.
3. API responde sin `evidence` o con lista vacía: renderizar respuesta normal sin inventar fuente/cita.

## Despliegue de prueba

Primero probar el APK por instalación local en emulador Android o dispositivo Android conectado a la misma red que el backend de desarrollo. Para pruebas desde fuera de la LAN, desplegar un servicio backend separado en Render apuntando exclusivamente a la base Neon de pruebas; nunca incorporar URL, claves o credenciales de producción en el APK.
