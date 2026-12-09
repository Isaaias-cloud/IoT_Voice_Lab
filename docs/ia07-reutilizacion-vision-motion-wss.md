# IA07 — Reutilización de la comunicación REST/WSS existente

## Dictamen

Voice Lab ya utilizaba el contrato de comunicación de los laboratorios de control. No se creó un endpoint, un WebSocket ni una arquitectura nueva. El ajuste aplicado consiste únicamente en admitir un dispositivo cuyo estado WSS explícito es `conectado`, aunque todavía no se haya recibido `device_ready`.

No se infiere preparación física: `device_conectado:true`, `device_connected` o `device_ready` solo establecen disponibilidad de transporte/dispositivo según los eventos recibidos. La ejecución sigue requiriendo sesión autenticada, vehículo autorizado, catálogo remoto, propuesta válida, control armado y respuesta REST válida con `id_ejecucion` para movimientos.

## Comparación

### Vision Lab

- `AuthSession` obtiene y conserva el JWT emitido por `/auth/login`.
- Consulta `/me/vehiculos` y selecciona un vehículo autorizado.
- Obtiene `/comandos/vehiculo/{id}` y resuelve `codigo` a `id_comando` del catálogo real.
- `WsClient` construye `wss://api-iot-26.duckdns.org/ws/vehiculo/{id}?token={jwt}` con el JWT dinámico.
- `RemoteCommandAdapter` publica mediante `POST /vehiculos/{id}/comando` y no envía mensajes de comando directamente por WSS.
- Procesa `nuevo_movimiento` y separa entrega REST/WSS de confirmación física.
- Su admisión remota se basa en el estado físico explícito `device_connected`, no en exigir `device_ready`.

### Motion Lab

- Reutiliza el mismo flujo de sesión, vehículos autorizados, catálogo y URL WSS dinámica.
- `RemoteCommandAdapter` llama al mismo `POST /vehiculos/{id}/comando` y valida la respuesta.
- El `WsClient` recibe `nuevo_movimiento`, `estado_ack`, `device_connected` y `device_ready`.
- Mantiene una política de prueba remota propia: su adaptador bloquea cuando el dispositivo físico está conectado. Esa política no se copió porque es específica del modo remoto de Motion Lab.

### Diferencia de Voice Lab

Voice Lab ya tenía `ApiClient.command`, `CommandController` y `WsClient` compatibles con ese contrato. El bloqueo adicional estaba en `app.js`: la propuesta se detenía si `deviceState.ready` era falso, y el controlador recibía `deviceState.ready` como `deviceConnected`. Por ello `estado_actual` con `device_conectado:true` quedaba visible pero no podía utilizarse.

## Ajuste aplicado

Se cambió solamente el criterio de disponibilidad de Voice Lab:

```js
deviceConnected: deviceState.connected
```

La decisión de ejecución ahora requiere `deviceState.connected`. El valor se obtiene exclusivamente de eventos WSS explícitos:

- `estado_actual` con `device_conectado:true`;
- `device_connected`;
- `device_ready`.

`ready` continúa conservándose y mostrándose como estado independiente. No se transforma `connected` en `ready`, no se generan eventos sintéticos y no se permite enviar cuando el estado es desconocido o desconectado.

El comando válido sigue recorriendo el flujo existente:

```text
Groq → validación de propuesta → catálogo codigo/id_comando
  → POST /vehiculos/{id}/comando con Bearer JWT y `conectado` igual al estado WSS explícito
    → backend publica nuevo_movimiento por WSS
    → Voice Lab y clientes WSS externos reciben el evento
```

El micrófono vuelve a `ready()` después de la decisión o la respuesta, por lo que no requiere otra activación manual.

## Archivos modificados

- `assets/js/app.js`: disponibilidad basada en conexión física explícita recibida por WSS.
- `tests/command-controller.test.js`: regresión para `connected:true` y `deviceReady:false` usando el payload REST existente.
- `docs/ia07-reutilizacion-vision-motion-wss.md`: este informe.

No se modificaron Vision Lab, Motion Lab, backend, RDS, firmware, Groq ni el reconocimiento de voz.

## Validación aislada

- La prueba de regresión confirma que un dispositivo explícitamente conectado, aunque todavía no preparado, utiliza `POST /vehiculos/4/comando` con `{ id_comando: 11, conectado: true, origen: "VOZ" }` y exige `id_ejecucion`.
- La prueba de `ApiClient` confirma el `POST` exacto, el encabezado `Authorization: Bearer {jwt}` y la URL del vehículo seleccionado sin usar red.
- Las pruebas existentes de `WsClient` confirman JWT dinámico, vehículo seleccionado, filtrado de otros vehículos y recepción del evento WSS.
- La prueba adicional confirma que `nuevo_movimiento` del vehículo seleccionado llega al consumidor de Voice Lab.
- Las pruebas de estado mantienen separados `conectado` y `preparado`.
- `npm run check`: aprobado.
- Suite frontend: 31/31 aprobadas.
- Suite Python auxiliar: 12/12 aprobadas.
- No se ejecutaron credenciales reales, solicitudes de producción, escrituras RDS, movimientos físicos ni hardware.

## Limitaciones

El despliegue no prueba el evento `nuevo_movimiento` en el canal productivo ni confirma movimiento físico. La observación externa requiere iniciar sesión con su propio JWT y conectarse al mismo vehículo; Voice Lab no expone tokens ni crea un canal adicional.

## Publicación

Commit publicado en `origin/main`: `0797f59` (`fix: reuse existing voice REST WSS command flow`).

GitHub Pages sirvió con HTTP 200 el sitio y los recursos `app.js`, `command-controller.js` y `ws-client.js`; la comprobación posterior confirmó el criterio `deviceState.connected`, el campo `conectado` dinámico y la URL WSS con JWT dinámico. No se verificó ejecución física.
