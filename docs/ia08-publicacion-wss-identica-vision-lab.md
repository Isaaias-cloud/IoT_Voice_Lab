# IA08 — Publicación WSS con el contrato existente

## Dictamen

Voice Lab ahora publica comandos mediante el contrato REST existente y depende únicamente de que el WSS autenticado esté abierto para emitirlos. El estado físico del ESP8266 se conserva como diagnóstico y como valor de `conectado`, pero no bloquea la publicación a clientes WSS cuando está apagado o es desconocido.

No se creó otro WebSocket, endpoint, simulación visible ni canal de hardware. No se reintrodujo `demo_remote`.

## Corrección histórica localizada

La revisión del historial de Vision Lab localizó `c66d923` (`feat: add remote WSS demonstration mode`). Esa corrección añadió un flujo separado:

```text
POST /vehiculos/{id}/demo-remota/comando
    → evento demo_remota_comando
    → solo clientes WSS autorizados
    → sin RDS, sin hardware, sin ejecución física
```

Ese flujo permite observar una publicación con el ESP apagado, pero no es el contrato solicitado por IA08: usa otro endpoint, otro evento y una semántica explícita de demostración. Por tanto, no se copió.

La implementación compartida que sí satisface IA08 es el endpoint normal:

```text
POST /vehiculos/{id}/comando
    → broadcast_to_devices cuando existe hardware
    → nuevo_movimiento a clientes WSS siempre que la solicitud sea válida
    → entregado=false y REGISTRADO_SIN_DISPOSITIVO cuando no existe hardware
```

El historial y los contratos locales de Vision Lab documentan este comportamiento del backend. Motion Lab utiliza el mismo endpoint en su prueba remota con el dispositivo declarado desconectado.

## Diferencia exacta en Voice Lab

Antes de IA08, Voice Lab tenía dos barreras que impedían el caso ESP apagado:

1. `app.js` no llamaba al controlador si `deviceState.connected` era falso.
2. `command-controller.js` rechazaba movimientos sin `deviceConnected` y exigía `id_ejecucion` incluso cuando el backend respondía correctamente `entregado:false`.

La primera condición confundía disponibilidad física con disponibilidad del canal WSS. La segunda confundía publicación a clientes con entrega al hardware.

## Implementación reutilizada

El flujo final es:

```text
login JWT
  → /me/vehiculos
  → /comandos/vehiculo/{id}
  → código Groq → id_comando autorizado
  → WSS abierto para el vehículo
  → POST /vehiculos/{id}/comando con Bearer JWT
  → nuevo_movimiento en el mismo canal WSS externo
```

La URL se genera con el JWT dinámico y el vehículo autorizado:

```text
wss://api-iot-26.duckdns.org/ws/vehiculo/{id}?token={jwt}
```

Cuando el estado físico es conocido, `conectado` refleja ese estado. Cuando es apagado o desconocido se envía `false`, pero ese campo no se trata como garantía de seguridad ni como prueba de que el hardware no recibirá el comando. La autoridad final permanece en el backend y en `entregado`/`estado_entrega` del evento.

La publicación requiere autenticación, vehículo autorizado, catálogo real, propuesta válida y WSS conectado. Si WSS está desconectado no se envía REST. DETENER conserva prioridad y puede registrarse con el mismo endpoint; no se reintentan respuestas tardías ni se reproducen comandos al reconectar.

`id_ejecucion` solo se exige cuando el backend informa `entregado:true`. Con `entregado:false` es normal que no exista token, por lo que el comando se considera publicado para clientes y no ejecutado físicamente.

## Corrección visual

Se ajustó el panel de voz sin rediseñarlo:

- transcripción con altura útil y límite interno de scroll;
- tarjetas de resultados en una fila independiente;
- textos de resultado acotados dentro de cada tarjeta;
- panel móvil con scroll interno para evitar superposición o recorte;
- espacios y rellenos reducidos.

La comprobación realizada es estática sobre la estructura CSS. No se declara validación visual manual en Chrome después de este commit.

## Pruebas

- `npm run check`: aprobado.
- Suite frontend: 33/33 aprobadas.
- Suite Python auxiliar: 12/12 aprobadas.
- WSS conectado con dispositivo apagado: publica REST con `conectado:false` y acepta `entregado:false` sin `id_ejecucion`.
- WSS conectado con dispositivo desconocido: usa el mismo flujo, sin inventar `device_ready`.
- WSS desconectado: bloquea el POST.
- `nuevo_movimiento`: recibido para el vehículo seleccionado.
- DETENER, respuestas tardías, duplicados, instrucciones consecutivas y reconexión: conservados por las pruebas existentes.
- No se ejecutaron login real, POST de producción, RDS, hardware ni movimiento físico.

## Archivos modificados

- `assets/js/app.js`
- `assets/js/command-controller.js`
- `assets/css/styles.css`
- `index.html`
- `tests/command-controller.test.js`
- `docs/ia08-publicacion-wss-identica-vision-lab.md`

Vision Lab, Motion Lab, backend, AWS, RDS, firmware, Groq y reconocimiento de voz no fueron modificados.

## Limitaciones

Las pruebas aisladas demuestran el contrato y el procesamiento local, no la recepción en el canal productivo. La confirmación real requiere que el usuario conecte su cliente WSS con un JWT autorizado y observe `nuevo_movimiento`. `entregado:false` confirma ausencia de entrega al socket de hardware, no ausencia absoluta de efectos físicos si el estado informado por el cliente está desactualizado.

## Publicación

Commit funcional publicado en `origin/main`: `ddb54e9` (`fix: publish voice commands without hardware dependency`).

GitHub Pages respondió HTTP 200 para `index.html`, `app.js`, `command-controller.js` y `styles.css`. La comprobación posterior confirmó el bloqueo únicamente por WSS, la aceptación de `entregado:false` sin `id_ejecucion`, el texto actualizado y las reglas CSS de delimitación.
