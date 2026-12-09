# IA05 — Hotfix crítico: Illegal invocation en Chrome

## Expresión original

En `WakeWordManager` el constructor almacenaba directamente:

```javascript
this.schedule = schedule;
this.cancelSchedule = cancelSchedule;
```

Con los valores por defecto, `schedule` era la referencia nativa `setTimeout`. En `beginCapture` se ejecutaba:

```javascript
this.captureDeadlineTimer = this.schedule(() => this.finishCapture('tiempo-maximo-de-captura'), this.maxCaptureMs);
```

El acceso como método de `WakeWordManager` hacía que Chrome invocara el timer nativo con `this` incorrecto, produciendo `TypeError: Illegal invocation` antes de iniciar la captura y antes de cualquier POST a `/voice/interpret`.

## Causa raíz confirmada

La causa fue la pérdida del contexto global de una función nativa de navegador almacenada como referencia. Las pruebas anteriores inyectaban funciones arrow o mocks que aceptaban cualquier contexto; por eso no reprodujeron la restricción de Chrome.

La regresión nueva usa funciones que lanzan `Illegal invocation` si `this !== globalThis`. Falla con la implementación original y pasa con el wrapper corregido.

No se encontraron otras referencias nativas almacenadas con este defecto en el flujo publicado. `setInterval`, `requestAnimationFrame` y `performance.now` permanecen como invocaciones directas en módulos auxiliares no usados por el flujo de producto.

## Código corregido

```javascript
const scheduleImpl = schedule ?? globalThis.setTimeout;
const cancelScheduleImpl = cancelSchedule ?? globalThis.clearTimeout;

this.schedule = (...args) => scheduleImpl.apply(globalThis, args);
this.cancelSchedule = (...args) => cancelScheduleImpl.apply(globalThis, args);
```

La inyección de temporizadores de las pruebas se conserva; únicamente se normaliza el contexto de llamada.

## Archivos modificados

- `assets/js/wake-word-manager.js`
- `assets/css/styles.css`
- `tests/wake-word-manager.test.js`
- `docs/ia05-hotfix-illegal-invocation.md`

No se modificaron backend, AWS, RDS, firmware, credenciales ni hardware.

## Resultado de pruebas

- `npm run check`: APROBADO.
- Suite frontend: 28/28 aprobadas.
- Suite Python auxiliar: 12/12 aprobadas.
- Regresión de contexto nativo: APROBADA.
- Flujo `carrito avanza` → captura → una solicitud multipart a `/voice/interpret`: APROBADO mediante transporte de prueba.
- Respuesta de Groq, comando identificado y bloqueo por dispositivo no preparado: APROBADO en pruebas aisladas.
- Reinicio automático y espera de siguiente `carrito`: APROBADO.
- Sin solicitudes de movimiento reales.

## Publicación

- Commit funcional: `b37ac8d` (`fix: preserve native browser timer context in wake word capture`).
- Push normal a `origin/main`, sin force push.

## Estado de GitHub Pages

GitHub Pages respondió HTTP 200 para raíz, `wake-word-manager.js` y `styles.css`. Con caché versionada se confirmó que Pages sirve `scheduleImpl.apply(globalThis, args)`, `cancelScheduleImpl.apply(globalThis, args)`, `captureDeadlineTimer` y el Grid CSS corregido.

## Limitaciones pendientes

No se realizó una solicitud real a Groq ni una prueba física en Chrome con credenciales reales. El error fue reproducido con una función de timer que aplica la misma restricción de contexto que Chrome y el flujo completo fue probado con mocks/transportes aislados.

