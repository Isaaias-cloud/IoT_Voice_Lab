# IoT Voice Lab

Aplicación independiente para convertir voz en propuestas de comandos de una excavadora IoT. La IA nunca envía movimientos: el usuario revisa y confirma cada propuesta.

## Arquitectura

```text
Micrófono → Frontend GitHub Pages → voice-api /voice/interpret
         → Gemini o Groq → propuesta Pydantic → confirmación humana
         → API IoT existente → evento WSS
```

- Frontend: HTML5, CSS3, Bootstrap 5 y JavaScript ES modules.
- Servicio auxiliar: FastAPI, autenticación delegada al backend principal, sin acceso a MySQL.
- Transporte IoT: contratos REST/WSS existentes; no se modifican.
- Modo local: simulación sin escrituras.

## Inicio local

```powershell
npm test
cd voice-api
python -m venv .venv
.\.venv\Scripts\python.exe -m pip install -r requirements.txt
Copy-Item .env.example .env
.\.venv\Scripts\python.exe -m uvicorn app.main:app --host 127.0.0.1 --port 8001
```

Abrir `index.html` mediante un servidor estático. Para probar voz real se necesita un servicio auxiliar configurado y claves introducidas directamente en `voice-api/.env`; nunca compartirlas en el chat ni publicarlas.

## Seguridad

- Audio máximo: 2 MiB y 8 segundos.
- MIME y firma de contenedor validos.
- Rate limit y concurrencia limitada.
- JWT solo hacia la API principal y el servicio auxiliar; nunca hacia Gemini/Groq.
- Códigos 7 (DEMO) y 11 (APAGAR) bloqueados.
- Catálogo e `id_comando` se resuelven desde la API autorizada.
- No se usa `innerHTML` para datos externos.

## Estado de validación

La auditoría local y la implementación están hechas. La API remota no resolvió DNS durante la auditoría, por lo que REST/WSS de producción, proveedores con claves reales, EC2 y GitHub Pages siguen pendientes y no deben presentarse como aprobados.

Ver [ESTADO_ACTUAL.md](ESTADO_ACTUAL.md), [docs/inventario-api.md](docs/inventario-api.md) y [docs/pruebas.md](docs/pruebas.md).

## IA-03

La activación CARRITO y el control directo opcional están documentados en [docs/ia03-activacion-voz.md](docs/ia03-activacion-voz.md) y [docs/ia03-interpretacion-semantica.md](docs/ia03-interpretacion-semantica.md). El frontend ofrece SpeechRecognition del navegador cuando existe y grabación manual como fallback; el servidor exige la palabra de activación y exactamente una entrada (audio o texto). El paquete EC2 y sus comandos están en [docs/ia03-despliegue-ec2.md](docs/ia03-despliegue-ec2.md).
