# IA09 — Demostraciones controladas completamente por voz

## Dictamen

Se incorporó una única demostración de voz segura y predefinida. No se modificó el backend, AWS, RDS, firmware, Vision Lab ni Motion Lab. La publicación usa el mismo `POST /vehiculos/{id_vehiculo}/comando` y el mismo canal WSS por vehículo que IA08.

La demostración no se ejecutó contra producción ni contra hardware durante esta fase.

## Auditoría de las demostraciones existentes

El proyecto original del carrito contiene:

- `POST /demos/ejecutar`, que reproduce una demo persistida y publica eventos WSS `nuevo_movimiento` con `id_demo`, `paso` y `total`.
- Verificación de autorización del usuario y del vehículo, límites de pasos y duración, bloqueo del código 7 y una comprobación obligatoria de conexión WebSocket de hardware.
- Un frontend con selector y botón de ejecución de demos.

Ese mecanismo no es compatible con una demostración de voz autónoma verificable sin hardware: requiere un `id_demo` persistido, un conjunto de movimientos administrado en RDS y una conexión de hardware activa. El selector y el botón tampoco cumplen el diseño de Voice Lab. No se reutilizó `demo_remote`, porque es otro endpoint y otro contrato.

## Alternativa implementada

La alternativa es una secuencia inmutable llamada **Baile de voz · secuencia segura**:

```text
AVANZAR → DETENER → GIRAR_DERECHA → DETENER → RETROCEDER → DETENER
→ GIRAR_IZQUIERDA → DETENER → AVANZAR → DETENER → GIRAR_DERECHA → DETENER
```

Los pasos de movimiento son exclusivamente los códigos `1, 4, 3, 2, 1, 4`. El código 7 nunca se usa y tampoco se admiten 0 ni 11 como pasos de movimiento. Cada paso dura 350 ms y tiene una pausa de 150 ms; el límite total local es 8 s.

Cada movimiento se publica con el contrato REST existente:

```json
{
  "id_comando": "resuelto desde el catálogo autorizado",
  "conectado": "estado WSS/dispositivo observado",
  "origen": "DEMO_VOZ"
}
```

Después de cada paso se publica `DETENER` mediante el mismo endpoint. El backend continúa siendo la autoridad de autorización, entrega y publicación WSS. Un cliente externo suscrito a `/ws/vehiculo/{id}?token=...` observa los eventos estándar `nuevo_movimiento`; no se creó otro WebSocket ni endpoint.

## Activación y cancelación

Se reconocen, sin botón adicional ni confirmación manual:

- “carrito baila”
- “carrito inicia la demo”
- “carrito haz una demostración”

La interfaz muestra el nombre y el paso actual en `demo-status`. Mientras la secuencia está activa, el reconocimiento continúa y acepta “carrito detente”. DETENER cancela los pasos pendientes y publica una parada. También cancela ante:

- pérdida de WSS;
- desactivación del micrófono;
- cierre o expiración de sesión;
- cambio de vehículo.

No se reanuda una demostración cancelada y una segunda ejecución simultánea se rechaza.

## Archivos modificados

- `assets/js/demo-runner.js`: detección de intención, plan fijo, límites y cancelación.
- `assets/js/app.js`: integración con el flujo REST/WSS, estado y cancelación.
- `assets/js/api-client.js`: señal opcional de cancelación para solicitudes en curso.
- `assets/js/wake-word-manager.js`: escucha interruptible durante la demo.
- `index.html`: indicador de nombre/progreso, sin selector ni botón de demo.
- `assets/css/styles.css`: fila compacta para el indicador sin superponer transcript/resultados.
- `tests/demo-runner.test.js` y `tests/wake-word-manager.test.js`: regresiones de activación, límites, secuencia, simultaneidad, cancelación e interrupción por voz.

## Validaciones

Ejecutadas localmente:

```text
node --check assets/js/app.js       PASS
node --check assets/js/demo-runner.js PASS
npm run check                        PASS
npm test                             38 aprobadas, 0 fallidas, 0 omitidas
```

Las pruebas de transporte usan dobles aislados; no realizan solicitudes reales, no usan API keys, no escriben RDS y no envían comandos al hardware.

## Limitaciones pendientes

No se declara verificada la ejecución real en Chrome, el cliente WSS externo ni el movimiento físico. La confirmación real requiere una sesión autorizada, WSS conectado y un dispositivo bajo las validaciones del backend. Si se requiere ejecutar una demo persistida administrada en RDS, debe revisarse por separado la conexión de hardware y la autorización del endpoint original `/demos/ejecutar`.

## Publicación

Commit funcional publicado en `origin/main`: `841b220` (`feat: add controlled voice demonstrations`).

Commit documental inicial publicado en `origin/main`: `5dcde4f` (`docs: record IA09 controlled voice demonstrations`).

GitHub Pages verificado por HTTP de solo lectura, con caché invalidada:

- índice: HTTP 200, contiene `demo-status`;
- `assets/js/app.js`: HTTP 200, importa `demo-runner.js`;
- `assets/js/demo-runner.js`: HTTP 200, contiene la secuencia fija;
- `assets/js/wake-word-manager.js`: HTTP 200;
- `assets/css/styles.css`: HTTP 200, contiene `demo-status`.

La comprobación no realizó login, solicitudes de voz, comandos REST, conexiones WSS ni movimientos.
