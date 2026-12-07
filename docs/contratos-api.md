# Contratos consumidos

## Login

`POST /auth/login` con `{email,password}` devuelve `access_token`, `refresh_token`, `token_type: bearer` y `expires_in`. La sesión conserva la respuesta; no fija una duración local.

## Catálogo

`GET /me/vehiculos` autoriza la selección. `GET /comandos/vehiculo/{id_vehiculo}` devuelve objetos con `id_comando`, `codigo`, `nombre`, `activo`. Los códigos 7 y 11 quedan bloqueados localmente; DETENER (0) es obligatorio.

## Comando

`POST /vehiculos/{id_vehiculo}/comando` recibe únicamente los campos soportados por el backend: `id_comando`, `conectado`, `origen` y, solo para renovaciones existentes, `id_ejecucion`. Voice Lab envía `conectado:false` y `origen:VOZ` después de confirmación. No envía `duracion_ms`.
