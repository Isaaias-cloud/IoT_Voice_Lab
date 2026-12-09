# IoT Voice Lab 5.3

IoT Voice Lab es una interfaz estática de control de voz para usuarios autenticados y vehículos autorizados. La interpretación semántica usa Groq como proveedor fijo (`openai/gpt-oss-20b` en el backend); el frontend no expone selector de proveedor ni credenciales.

## URLs

- Repositorio: <https://github.com/Isaaias-cloud/IoT_Voice_Lab>
- GitHub Pages: <https://isaaias-cloud.github.io/IoT_Voice_Lab/>
- API IoT existente: <https://api-iot-26.duckdns.org>
- WSS existente: `wss://api-iot-26.duckdns.org`

## Flujo de producto

1. La persona inicia sesión con la cuenta autorizada.
2. El frontend carga sus vehículos y el catálogo real; no crea vehículos ni comandos simulados.
3. Un clic activa la escucha continua del navegador.
4. La palabra completa `carrito` inicia una captura de una sola instrucción. Los resultados finales y aproximadamente 800 ms de silencio delimitan la frase; hay hasta 5 s para empezar y 8 s por instrucción.
5. Solo la instrucción asociada a `carrito` se envía como texto a `POST /voice/interpret` con `provider=groq`.
6. La propuesta se valida contra el catálogo autorizado y se ejecuta automáticamente únicamente si es válida y el dispositivo está disponible.
7. `DETENER` invalida interpretaciones pendientes y conserva prioridad sobre respuestas tardías. WSS informa conexión, publicación y entrega; no se presenta como prueba de ejecución física.

La interfaz publicada contiene únicamente login y control de voz. No ofrece modo local, vehículos simulados, modo remoto de prueba, confirmación manual, cancelación de propuesta, grabación manual, JSON crudo ni paneles técnicos. Los adaptadores de simulación y las pruebas permanecen en el repositorio como soporte interno y no se conectan al flujo del producto.

## Arquitectura y contratos

El backend IoT principal conserva autenticación JWT, REST, RDS, WebSocket, CONTROL, Vision Lab y Motion Lab. El único contrato nuevo es `POST /voice/interpret`; no se registró `demo_remote` ni se modificó el contrato existente de comandos. El backend externo no se modifica desde este repositorio.

`voice-api/` es un auxiliar histórico local para pruebas aisladas; no es el servicio productivo ni debe copiarse a EC2 como sustituto del backend principal.

## Desarrollo y pruebas

```powershell
npm test
npm run check
Set-Location voice-api
python -m pytest -q tests
```

No se usan claves reales, solicitudes reales a Gemini/Groq, AWS, RDS ni hardware durante las pruebas locales. Para el alcance y la evidencia completa, consultar [docs/ia05-producto-final.md](docs/ia05-producto-final.md).

## Límites declarados

- SpeechRecognition depende de la implementación y permisos del navegador.
- La recuperación del motor usa una sola instancia y no inicia una segunda sesión concurrente.
- Sólo `device_ready` habilita movimientos; `device_connected` indica conexión sin handshake completo. `DETENER` sigue siendo una acción independiente de seguridad.
- Un evento WSS o HTTP 2xx no garantiza movimiento físico.
- No se modifican `.env`, ACL, servicios, Caddy, EC2, RDS, firmware, Vision Lab ni Motion Lab.
