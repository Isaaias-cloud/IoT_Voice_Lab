# IA05 — Producto final de IoT Voice Lab

Fecha: 2026-12-09 (America/Mexico_City)

## Dictamen

**APTO PARA PUBLICACIÓN DEL FRONTEND, con límites operativos declarados.** La interfaz publicada se transformó en un producto autenticado de control de voz. No se modificó el backend externo, AWS, RDS, ACL, `.env`, Caddy, Vision Lab, Motion Lab, firmware ni hardware.

La publicación no implica despliegue del endpoint `POST /voice/interpret` ni habilita comandos físicos por sí sola. La compatibilidad depende del backend IoT principal y de la disponibilidad real del vehículo.

## Archivos modificados

- `index.html`: sólo dos pantallas, login y control.
- `assets/css/styles.css`: layout sin scroll de página en escritorio, áreas internas desplazables y adaptación móvil/landscape.
- `assets/js/app.js`: login obligatorio, carga de catálogo real, proveedor Groq fijo, cola, autoejecución y recuperación de sesión.
- `assets/js/wake-word-manager.js`: máquina de estados, escucha continua, recuperación de una instancia, delimitación y deduplicación.
- `assets/js/command-controller.js`: ejecución remota condicionada a dispositivo e `id_ejecucion`, prioridad de DETENER e invalidación de respuestas tardías.
- `tests/command-controller.test.js`, `tests/wake-word-manager.test.js`: regresiones de IA05.
- `README.md`, `docs/arquitectura.md`, `docs/pruebas.md`, `docs/conclusiones.md`, `ESTADO_ACTUAL.md`, `AUTORIZACIONES.md`: documentación del producto final.

No se eliminaron adaptadores/mocks del repositorio; permanecen sólo como soporte interno y no son accesibles desde el flujo publicado.

## Funcionalidad retirada de la interfaz

Se retiraron del producto publicado:

- acceso local o simulado;
- vehículos y catálogos simulados;
- modo remoto de prueba y switch de armado;
- selector Gemini/Groq;
- grabación manual, waveform y cancelación de grabación;
- confirmación/cancelación manual de propuestas;
- JSON crudo y consola técnica;
- controles que permitían ejecutar fuera del flujo autenticado.

El producto usa una sola ruta de IA: `provider=groq`. El modelo operativo configurado por el backend es `openai/gpt-oss-20b`.

## Estados y escucha

La máquina implementada es:

`MICROFONO_DESACTIVADO`, `ESPERANDO_CARRITO`, `CAPTURANDO_INSTRUCCION`, `INTERPRETANDO`, `EJECUTANDO`, `RECUPERANDO_ESCUCHA`, `ERROR`.

La intención persistente de escucha (`enabled`) no se confunde con la instancia del navegador, la captura ni la solicitud de IA. `onend` programa la recuperación de la misma instancia incluso durante interpretación/ejecución; `disable()` cancela el reinicio.

- `carrito` se reconoce sólo como palabra completa.
- Tras `carrito` hay hasta 5 s para empezar.
- Una instrucción tiene hasta 8 s.
- El último resultado final se cierra tras aproximadamente 800 ms de silencio.
- Sólo se envía a IA el texto asociado a la activación, no una conversación completa.
- La cola conserva el orden y no impone un máximo de instrucciones por sesión.
- El mismo resultado final por índice y texto no se procesa dos veces.

## Ejecución segura

Una propuesta debe ser válida, pertenecer al catálogo autorizado y no contener negación, ambigüedad ni múltiples órdenes. Los movimientos se bloquean sin evento `device_connected`; no se envía una segunda solicitud por una respuesta tardía. El comando remoto conserva el contrato existente:

```json
{
  "id_comando": 0,
  "conectado": false,
  "origen": "VOZ"
}
```

Para movimiento, el resultado debe incluir `id_ejecucion`. `DETENER` incrementa la generación, vacía la cola, cancela la propuesta y conserva prioridad aunque hubiera una interpretación en vuelo. Una respuesta HTTP 2xx o un evento WSS se presenta como publicación/entrega, nunca como confirmación física.

La expiración de JWT intenta la renovación rotatoria una sola vez; si falla, se desactiva la escucha, se desconecta WSS y se muestra login.

## Resultados de pruebas

| Prueba | Resultado |
|---|---:|
| `npm run check` | APROBADO |
| Suite frontend | 19/19 aprobadas |
| 30 instrucciones consecutivas en una sesión | APROBADO |
| Reactivación tras `onend` con una sola instancia | APROBADO |
| Separación `carrito` / instrucción siguiente | APROBADO |
| Silencio de 800 ms y espera de 5 s | APROBADO |
| Dedupl. de resultado final | APROBADO |
| Dispositivo no disponible | APROBADO |
| `DETENER` frente a respuesta tardía | APROBADO |
| Identificador `id_ejecucion` | APROBADO |
| `python -m pytest -q voice-api/tests` | 12/12 aprobadas |
| Solicitudes reales Gemini/Groq | NO EJECUTADAS |
| AWS, RDS, hardware, movimiento físico | NO EJECUTADOS |

Las pruebas existentes de autenticación, renovación JWT, HTTPS/WSS y filtrado por vehículo siguen incluidas en las 19 pruebas frontend.

## Contratos y regresión

No se modificó código del backend principal. Por tanto, los contratos REST/WSS, autenticación, CONTROL, Vision Lab, Motion Lab y las 50 rutas originales documentadas por IA04 permanecen fuera del diff. El único endpoint incorporado por el backend histórico de IA03/IA04 sigue siendo `POST /voice/interpret`; `demo_remote` no se reintroduce.

El frontend mantiene el contrato de comandos existente y no añade campos REST. La evidencia OpenAPI de IA04 queda vigente; no se generó una OpenAPI nueva sin ejecutar backend real.

## Responsive y límites de evidencia

Se verificó estáticamente que:

- `html, body` no generan scroll de página en escritorio;
- el shell usa `100dvh` y áreas flex/grid con `min-height:0`;
- la transcripción es el área interna desplazable;
- existen media queries para móvil, portrait, landscape bajo y safe areas.

No se presenta una captura de navegador ni una prueba de audio real como evidencia. La comprobación manual en Chrome/Android/iOS y el comportamiento del proveedor SpeechRecognition dependen de permisos, navegador y red.

## Publicación

- Commit de cierre: pendiente de obtener al finalizar esta ejecución.
- Push: normal a `origin/main`, sin force push.
- Pages: se verificará la raíz y sus recursos estáticos por HTTPS después del push.

## Riesgos y bloqueadores reales

- El backend/EC2 debe tener instalado y configurado el endpoint compatible, `python-multipart` y sus claves fuera del frontend; esta tarea no despliega ni modifica esos componentes.
- FFprobe y cualquier requisito del backend siguen siendo responsabilidad del procedimiento IA03.6; no se instalan aquí.
- No hay evidencia de movimiento físico ni de disponibilidad de hardware.
- Un evento de transporte no equivale a ejecución física.
- SpeechRecognition puede no estar disponible o puede aplicar políticas propias del navegador.

## Decisiones no autorizadas que no se realizaron

No se accedió a AWS, RDS ni GitHub remoto mediante API; no se usaron claves reales; no se modificaron servicios, ACL, `.env`, Caddy ni tareas; no se reinició FastAPI; no se enviaron comandos al hardware; no se modificaron Vision Lab, Motion Lab ni el backend externo.

