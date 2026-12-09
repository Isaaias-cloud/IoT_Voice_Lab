# IA06 — Integración REST, RDS y WSS

Fecha: 2026-12-09

## Causa raíz comprobada

El flujo de voz y Groq ya funcionan. El bloqueo restante está en la disponibilidad inicial del dispositivo:

- El backend emite `device_ready` cuando el ESP8266 completa el handshake.
- Ese evento se publica a los clientes WSS que ya están suscritos.
- Cuando Voice Lab inicia sesión después de que el ESP8266 ya está conectado/preparado, el cliente recibe `estado_actual`, que contiene `device_conectado`, pero no contiene `device_ready`, protocolo ni `listo`.
- El backend no repite `device_ready` al conectar un nuevo cliente y no existe un endpoint REST de estado de handshake.
- Por seguridad, Voice Lab no convierte `device_conectado` en `preparado`; por tanto bloquea movimientos con dispositivo desconocido o conectado sin handshake confirmado.

El frontend original tampoco ofrece un replay fiable de `device_ready`; usa `device_conectado` para presencia física, pero no distingue preparación de handshake. Su valor inicial `deviceConnected = true` no se reutilizó porque sería inseguro.

## Flujo REST/RDS/WSS

La ejecución conserva los contratos reales:

1. `POST /voice/interpret` devuelve una propuesta semántica.
2. El catálogo autorizado resuelve el código a `id_comando` real.
3. Sólo con JWT válido, vehículo autorizado y estado `device_ready`, el frontend envía:

```json
{
  "id_comando": 11,
  "conectado": false,
  "origen": "VOZ"
}
```

4. `POST /vehiculos/{id_vehiculo}/comando` valida el catálogo, registra estado/historial mediante RDS y publica `nuevo_movimiento`.
5. El cliente WSS muestra la publicación y su estado de entrega.
6. `estado_ack` se muestra como ACK del dispositivo, sin afirmar movimiento físico.
7. `DETENER` mantiene prioridad e invalida respuestas tardías.

No se usa `conectado:false` como protección. La protección es la decisión previa basada en `device_ready`.

## Correcciones aplicadas

- `assets/js/app.js`
  - Actividad WSS compacta con los últimos cinco eventos reales.
  - Separación visible entre transporte WSS, dispositivo y último evento.
  - Último comando se actualiza con `nuevo_movimiento`.
  - Resultado distingue interpretación, envío REST, publicación WSS, entrega y ACK.
  - No genera eventos WSS ficticios desde la respuesta REST.
- `index.html`
  - Panel compacto de actividad WSS.
- `assets/css/styles.css`
  - Ajuste puntual para que transcripción, resultados y actividad no se superpongan.
  - Sólo las áreas de actividad/transcripción tienen desplazamiento interno; no se ocultan paneles esenciales.
- `assets/js/ws-state.js`
  - `estado_actual` con `device_conectado:true` produce estado conectado, nunca preparado.
  - Sólo `device_ready` habilita ejecución.
  - Soporta indicadores independientes de conectado/preparado/desconectado/desconocido.
- `tests/ws-state.test.js`
  - Cubre ESP conectado antes del cliente y ausencia de preparación.
- El reconocimiento, delimitación, Groq y temporizadores no fueron modificados.

## Resultado de pruebas

- `npm run check`: APROBADO.
- Suite frontend: 29/29 aprobadas.
- Suite Python auxiliar: 12/12 aprobadas.
- Interpretación con dispositivo desconectado/desconocido: se conserva; ejecución bloqueada.
- `estado_actual` no habilita movimiento.
- `device_connected` no habilita movimiento.
- `device_ready` habilita preparación.
- `nuevo_movimiento` y `estado_ack` no inventan estado físico.
- Duplicados, DETENER e instrucciones consecutivas: APROBADOS.
- Solicitudes reales de movimiento/RDS/hardware: NO EJECUTADAS.

## Bloqueo pendiente

Para completar de forma verificable el caso “ESP8266 preparado antes de iniciar sesión”, el backend debe hacer una de estas correcciones mínimas:

1. incluir en `estado_actual` campos explícitos como `device_preparado`, `protocolo` y `sesion`; o
2. reenviar `device_ready` al cliente inmediatamente después de autenticarlo cuando exista un handshake vigente.

No se aplicó ninguna de las dos porque IA06 prohíbe modificar el backend de producción. Marcar preparado desde `device_conectado` sería una debilitación de seguridad.

## Procedimiento de validación física controlada

Cuando exista autorización separada:

1. Verificar commit/backend y contrato de replay de preparación.
2. Iniciar el ESP8266 y confirmar `device_connected` + `device_ready`.
3. Iniciar sesión en Voice Lab y verificar WSS, dispositivo preparado y último evento.
4. Pronunciar una sola instrucción autorizada.
5. Confirmar una única solicitud REST con `id_comando` real y `origen:VOZ`.
6. Verificar respuesta REST, `nuevo_movimiento`, entrega y `id_ejecucion`.
7. Verificar `estado_ack` si el firmware lo emite.
8. Ejecutar DETENER y confirmar que no se reanuda una respuesta tardía.
9. Registrar evidencia de RDS/WSS sin exponer tokens.

No se ejecutó este procedimiento durante IA06.

## Publicación

Commit funcional publicado en `origin/main`: `0e949fc` (`feat: expose real WSS command activity`).

La verificación de GitHub Pages se realizó después del push para los recursos principales:

- `index.html`
- `assets/js/app.js`
- `assets/js/ws-state.js`
- `assets/css/styles.css`

Resultado: HTTP 200 y contenido corregido servido por Pages. No se verificó movimiento físico ni ejecución contra el dispositivo.

