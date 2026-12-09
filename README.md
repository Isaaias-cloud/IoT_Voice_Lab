# IoT Voice Lab 5.3

IoT Voice Lab convierte una instrucción de voz en una propuesta JSON validada. La IA interpreta; la persona confirma o cancela. El frontend nunca ejecuta movimientos automáticamente ni envía comandos al recuperar una conexión.

## URLs

- Repositorio: <https://github.com/Isaaias-cloud/IoT_Voice_Lab>
- GitHub Pages: <https://isaaias-cloud.github.io/IoT_Voice_Lab/>
- API IoT existente: <https://api-iot-26.duckdns.org>
- WSS existente: `wss://api-iot-26.duckdns.org`

## Arquitectura definitiva

```text
Micrófono o SpeechRecognition explícito
        ↓
Frontend estático en GitHub Pages
        ↓ REST multipart + JWT
Backend IoT principal: POST /voice/interpret
        ↓
Groq predeterminado o Gemini alternativo
        ↓ propuesta validada
Confirmación humana → REST de comando existente → evento WSS existente
```

El backend principal conserva sus contratos REST, autenticación JWT, RDS, WebSocket, Vision Lab y Motion Lab. `POST /voice/interpret` clasifica y valida; no registra movimientos ni controla hardware por sí mismo.

El directorio `voice-api/` es un auxiliar local histórico para pruebas de laboratorio. No es el servicio productivo definitivo ni debe copiarse a EC2 como sustituto del backend principal. La sincronización de las correcciones que ya existen en producción está preparada en [docs/ia04-backend-production-sync.patch](docs/ia04-backend-production-sync.patch).

## Uso

1. Abrir la página publicada o `index.html` mediante un servidor estático.
2. Usar «Continuar en modo local» para practicar sin red ni escrituras.
3. Para el flujo remoto, iniciar sesión con una cuenta autorizada.
4. Activar explícitamente la escucha o grabar una frase completa.
5. Pronunciar la palabra completa `carrito` y una sola instrucción.
6. Revisar la transcripción, JSON, código y duración.
7. Confirmar o cancelar. El botón `DETENER` invalida propuestas pendientes y tiene prioridad.

Groq aparece como proveedor predeterminado porque superó las pruebas semánticas reales históricas documentadas. Gemini permanece disponible como alternativa y muestra una advertencia: la disponibilidad de su nivel gratuito no está garantizada. No se activa facturación ni se realizan reintentos automáticos entre proveedores.

## Desarrollo local

```powershell
npm install
npm test
cd voice-api
python -m venv .venv
.\\.venv\\Scripts\\python.exe -m pip install -r requirements.txt
Copy-Item .env.example .env
.\\.venv\\Scripts\\python.exe -m pytest tests
```

Para el frontend basta un servidor estático. Las claves solo se introducen localmente en el auxiliar de laboratorio cuando sea necesario; nunca se publican ni se pegan en el chat.

## Seguridad y límites

- El micrófono requiere una acción explícita y se desactiva al ocultar la página.
- No existe reconocimiento permanente en segundo plano.
- El audio está limitado a 2 MiB y 8 segundos; el texto a 500 caracteres.
- La palabra de activación debe ser `carrito` como palabra completa.
- Se rechazan negaciones, ambigüedad, múltiples instrucciones, prompt injection y códigos no autorizados.
- Los códigos 7 (`DEMO`) y 11 (`APAGAR`) permanecen bloqueados.
- JWT se renueva mediante `/auth/refresh` con rotación; ningún token se envía a Groq o Gemini.
- El modo local es el predeterminado y no escribe en API, RDS, WSS ni hardware.
- Las salidas externas se muestran con `textContent`; no se usa `innerHTML` para datos externos.
- La validación SSL permanece activa. La corrección de producción usa `certifi==2026.11.20` y `SSL_CERT_FILE`; no desactiva certificados.

## Pruebas y evidencia

Las pruebas automatizadas locales están en `tests/` y `voice-api/tests/`. Cubren propuesta estricta, códigos bloqueados, negación, órdenes múltiples, activación, expiración, cancelación, prioridad de `DETENER`, desconexiones y ausencia de duplicación.

El resultado histórico real obtenido con Groq desde AWS fue **11/11** para las entradas semánticas documentadas en [docs/pruebas.md](docs/pruebas.md). No es una nueva ejecución de Codex ni una prueba física. No se afirma prueba desde celular, audio real ni hardware conectado sin evidencia separada.

La validación local IA03.6.8 está en [docs/ia03-6-8-validacion-integral-despliegue.md](docs/ia03-6-8-validacion-integral-despliegue.md).

## Limitaciones conocidas

- Gemini está configurado como alternativa, pero su cuota gratuita puede no estar disponible.
- La interpretación de producción depende de las claves y del catálogo autorizado del backend.
- FFprobe y `python-multipart` son prerrequisitos de producción documentados; no se instalan automáticamente desde GitHub Pages.
- La recepción de un evento WSS confirma publicación, no ejecución física.
- El servicio auxiliar local no representa la arquitectura productiva.

## Conclusiones académicas

El proyecto separa activación, captura, interpretación semántica, validación, confirmación humana y transporte IoT. Esta separación permite probar IA y seguridad sin convertir una respuesta del modelo en una orden física automática. La solución mantiene los contratos existentes y agrega una única ruta de interpretación, con Groq como proveedor operativo predeterminado y Gemini como alternativa sujeta a disponibilidad.
