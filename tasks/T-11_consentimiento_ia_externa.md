# T-11: Consentimiento explícito para IA externa

## Objetivo

Evitar que mensajes de texto lleguen a proveedores externos sin consentimiento
explícito de la persona usuaria y explicar cuándo el backend aún no permite el
procesamiento externo.

## Alcance

- El endpoint de chat rechaza solicitudes si el usuario no tiene consentimiento
  persistido y si la solicitud no confirma `external_ai_consent=true`, antes de
  consultar o modificar conversaciones.
- El consentimiento se puede aceptar o revocar con un endpoint autenticado; la
  app vuelve a pedir confirmación al iniciar una nueva sesión.
- La voz Live mantiene su consentimiento explícito por sesión.
- La migración 003 revoca los consentimientos anteriores que pudieron quedar
  aceptados implícitamente al registrarse.
- La migración se prepara para aplicar explícitamente antes de habilitar el
  proveedor externo en producción; no se ejecuta desde la app ni desde este
  cambio.
- `LLM_EXTERNAL_DATA_APPROVED` permanece como control global del backend y no se
  habilita con este cambio.

## Validación

- Pruebas backend: bloqueo sin consentimiento y con aprobación global apagada.
- Pruebas móviles: aviso de consentimiento, rechazo sin reenvío y aceptación
  con reintento autorizado.
