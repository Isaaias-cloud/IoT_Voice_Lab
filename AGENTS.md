# IoT Voice Lab — instrucciones persistentes

## Alcance

- Este repositorio es independiente de CONTROL, IoT Vision Lab, IoT Motion Lab y del backend principal.
- No editar esos proyectos ni importar módulos desde sus directorios.
- No usar `device_token`, secretos, credenciales RDS ni claves de proveedor en el frontend.
- El servicio auxiliar interpreta y propone; nunca ejecuta comandos.
- Toda propuesta necesita confirmación humana. DETENER conserva un camino independiente.

## Desarrollo

Frontend estático: `index.html` y `assets/js/`.

Servicio auxiliar: `voice-api/`, con `POST /voice/interpret` como única ruta funcional propia.

Pruebas locales:

```powershell
npm test
python -m pytest voice-api/tests
```

No afirmar que Gemini, Groq, REST o WSS fueron probados en producción sin evidencia en `ESTADO_ACTUAL.md`.

## IA-03

- CARRITO es activación de palabra completa, no autorización.
- No enviar escucha ambiental continua a Gemini/Groq.
- La entrada al servicio auxiliar es exactamente audio o texto, nunca ambas.
- El backend debe rechazar propuestas sin CARRITO, negaciones, múltiples órdenes o prompt injection.
- El control directo requiere habilitación explícita, armado y simulación o prueba remota autorizada con hardware desconectado.
