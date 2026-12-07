# Guía Android/iOS

- Usar HTTPS para GitHub Pages y el servicio auxiliar.
- Conceder micrófono solo al pulsar **Iniciar grabación**.
- Si `MediaRecorder.isTypeSupported` no acepta WebM, el frontend prueba OGG/MP4; el backend valida el MIME y la firma real.
- Mantener la pantalla activa durante los 8 segundos máximos.
- Probar permiso denegado, silencio, cancelación y cambio de proveedor.
- No guardar grabaciones por defecto ni pegar tokens en capturas.
