# Beta privada de AuraMind para Android

El flujo `.github/workflows/firebase-beta.yml` compila y distribuye un APK al modificar `mobile/` en `main` o al ejecutarlo manualmente desde Actions. Está desactivado hasta completar la configuración.

1. En GitHub crea el entorno `firebase-beta` y restringe los despliegues a la rama `main`.
2. En Google Cloud usa una cuenta de servicio dedicada con el rol Firebase App Distribution Admin en el proyecto de AuraMind. Configura [Workload Identity Federation para GitHub](https://github.com/google-github-actions/auth#workload-identity-federation-through-a-service-account). Restringe la confianza al ID numérico del repositorio y a `refs/heads/main`. Concede a esa identidad el rol Workload Identity User sobre la cuenta de servicio.
3. En el entorno de GitHub agrega las variables `GCP_WIF_PROVIDER` (ruta completa del proveedor), `FIREBASE_SERVICE_ACCOUNT` (correo de la cuenta de servicio) y `FIREBASE_APP_ID` (ID de aplicación Android que comienza con `1:` y contiene `:android:`).
4. Agrega los secretos `BETA_KEYSTORE_BASE64`, `BETA_KEY_ALIAS`, `BETA_STORE_PASSWORD`, `BETA_KEY_PASSWORD` y `FIREBASE_TESTERS` (correos autorizados separados por comas). Nunca subas el almacén de claves al repositorio. Para actualizar sin desinstalar se necesita el mismo certificado que en la beta instalada. La beta local usa la firma de depuración. Si esa clave se comparte con otras aplicaciones, conviene migrar a una firma exclusiva antes de activar el flujo. Cambiar el certificado puede obligar a reinstalar y perder datos locales.
5. Crea la variable **del repositorio** `FIREBASE_BETA_ENABLED` con valor `true` al terminar. Ejecuta **Actions → AuraMind Android beta → Run workflow** en `main`. El primer ensayo debe enviarse únicamente a la cuenta de prueba autorizada.

Comprueba en Firebase la versión, el código de compilación y la recepción de la invitación. Android pide confirmar la actualización. Cada nueva ejecución suma dos al número de ejecución para superar el código 2 de la beta local. Al publicar manualmente otra versión, comprueba que el siguiente código siga siendo superior.

Para detener las distribuciones futuras cambia `FIREBASE_BETA_ENABLED` a `false`. Cancela por separado cualquier ejecución en curso.
