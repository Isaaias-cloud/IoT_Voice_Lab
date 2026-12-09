# IA05 — Corrección funcional definitiva

Fecha: 2026-12-09 (America/Mexico_City)

## Dictamen

Corrección aplicada localmente y lista para publicación normal. No se modificaron backend, AWS, RDS, firmware, credenciales, ACL, `.env`, Caddy ni hardware.

La prueba real descrita no puede repetirse contra Groq/WSS desde este entorno sin usar credenciales ni producir escrituras. Sí se reprodujeron localmente las secuencias determinantes con mocks: resultado final seguido de `onend`, activación e instrucción en eventos separados, reinicio, deduplicación y bloqueo de ejecución por dispositivo no preparado.

## Causas raíz

1. **La instrucción no llegaba a los campos de resultado.** La captura sólo llamaba `onInstruction` después del temporizador de silencio. No existía un callback visual para una captura ya reconocida, y la ruta de ejecución actualizaba comando/resultado después de `confirm()`. Si el dispositivo estaba desconectado, salía antes de presentar el comando identificado y el resultado de interpretación.
2. **El ciclo del motor y el ciclo de la instrucción estaban acoplados.** Tras `onend`, el estado pasaba a `RECUPERANDO_ESCUCHA`. Si `carrito` y la instrucción siguiente llegaban en reconocimientos distintos, la segunda entrada sin otra palabra de activación era descartada. El temporizador pendiente no se borraba, pero la continuación sí se perdía.
3. **El evento `estado_actual` se pintaba como estado WSS.** `app.js` asignaba `event.event` directamente a `wss-status`; por eso se mostraba `estado_actual`. Además, cualquier estado de transporte distinto de `connected` marcaba el dispositivo como desconectado. Ninguno de esos valores distingue transporte, conexión física o handshake.
4. **La interfaz exponía estados internos.** La máquina mostraba textos como `RECUPERANDO_ESCUCHA · motor-de-voz-finalizado`, que eran útiles para diagnóstico pero no para la persona operadora.
5. **La caja de transcripción tenía un máximo de 13 rem.** En la composición actual, encabezado, métricas y panel de seguridad reducían aún más el espacio útil.

## Correcciones

### Reconocimiento

- `WakeWordManager` conserva `captureActive`, piezas capturadas y temporizadores durante `onend`.
- Una continuación recibida en `RECUPERANDO_ESCUCHA` completa la misma instrucción sin exigir repetir `carrito`.
- `onstart` restaura `ESPERANDO_CARRITO` o `CAPTURANDO_INSTRUCCION` según exista captura pendiente.
- La misma instancia se reinicia automáticamente; `disable()` cancela el reinicio.
- Resultados parciales sólo actualizan transcripción y diagnóstico; únicamente resultados finales entran al flujo.
- La deduplicación usa índice/texto con ventana temporal para no duplicar una finalización ni bloquear indefinidamente una instrucción posterior legítima.
- `onCapture` muestra de inmediato la última instrucción reconocida; el temporizador de 800 ms sigue siendo quien la encola para IA.

### Interpretación y ejecución

- La instrucción se envía a `POST /voice/interpret` con Groq aunque el dispositivo esté desconectado.
- Se muestran por separado instrucción, comando identificado y resultado de interpretación.
- Un dispositivo no preparado bloquea sólo el movimiento: `Interpretado correctamente; ejecución bloqueada por dispositivo desconectado o no preparado.`
- No se usa `conectado:false` como protección; la decisión se toma antes de `POST /vehiculos/{id}/comando`.
- Se conserva `DETENER`, invalidación de respuestas tardías y requisito de `id_ejecucion` para movimientos remotos.

### WSS

Se añadió `assets/js/ws-state.js` con estados independientes:

- transporte WSS: conectado/desconectado;
- dispositivo: desconocido, conectado, preparado o desconectado;
- último evento recibido.

`estado_actual` usa únicamente `device_conectado`; no se interpreta el nombre del evento como conexión. `device_ready` es el único evento que habilita preparación para movimiento. `nuevo_movimiento`, `estado_ack` y telemetría no inventan preparación física.

### Interfaz y diagnóstico

- Estados visibles traducidos a mensajes: “Esperando la palabra carrito”, “Capturando instrucción”, “Interpretando con Groq”, “Recuperando micrófono”.
- Groq distingue configurado, interpretando, interpretación verificada y respuesta rechazada.
- Se agregaron trazas internas seguras para resultados parcial/final, activación, captura, solicitud/respuesta IA, validación, decisión de ejecución y reinicio. Sólo se registran metadatos; no se almacenan JWT, claves ni conversaciones completas.
- La transcripción usa un área interna más grande, varias líneas completas y desplazamiento propio. El shell conserva `100dvh` y no añade scroll de página en resoluciones normales.

## Archivos modificados

- `assets/js/app.js`
- `assets/js/wake-word-manager.js`
- `assets/js/ws-state.js`
- `assets/css/styles.css`
- `index.html`
- `tests/wake-word-manager.test.js`
- `tests/ws-state.test.js`

## Pruebas

| Caso | Resultado |
|---|---:|
| `npm run check` | APROBADO |
| Suite frontend completa | 27/27 aprobadas |
| Python auxiliar `voice-api/tests` | 12/12 aprobadas |
| `carrito avanza` final | APROBADO |
| `onend` inmediato tras final | APROBADO |
| `carrito` e instrucción separados con reinicio | APROBADO |
| Reinicio automático sin segunda instancia | APROBADO |
| Parciales repetidos sin ejecución | APROBADO |
| Una única captura para IA | APROBADO |
| Comando visible antes del bloqueo físico | APROBADO por flujo aislado |
| Dispositivo desconectado/no preparado | APROBADO |
| Tiempo máximo de captura e incompleta | APROBADO |
| Transporte real de prueba a `/voice/interpret` | APROBADO; exactamente una solicitud |
| Segunda instrucción sin clic manual | APROBADO |
| WSS separado de estado de dispositivo | APROBADO |
| 30 instrucciones consecutivas | APROBADO |
| Solicitudes reales a Groq, RDS o movimiento | NO EJECUTADAS |

La visualización automatizada de escritorio/celular quedó limitada porque el navegador de verificación no permite abrir páginas `localhost` ni `file:`. La evidencia estática de CSS confirma layout `100dvh`, métricas compactas, transcripción con scroll interno y media queries para móvil/landscape; se requiere una revisión manual en Chrome para una evidencia visual real.

Las aserciones estáticas adicionales confirmaron que los paneles no usan `overflow:hidden`, que la voz usa CSS Grid con fila flexible y que sólo `.transcript-box` usa desplazamiento interno.

## Publicación

- Commit funcional final: `718aa13` (`IA05 fix voice delimitation and responsive layout`).
- Push normal a `origin/main`, sin force push: `b6309ae..718aa13`.
- GitHub Pages respondió HTTP 200 en raíz, CSS, app principal, wake manager, reducer WSS, command controller y favicon.

## Limitaciones

- No se validó una solicitud real a Groq ni un evento WSS real en esta corrección.
- No se modificó el backend; si el contrato productivo no entrega `id_ejecucion` para movimientos, debe informarse antes de cualquier despliegue.
- HTTP 2xx, `entregado` y WSS no prueban movimiento físico.

