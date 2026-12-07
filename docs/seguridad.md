# Seguridad

El servicio no copia `JWT_SECRET`, no accede a MySQL/RDS y no expone claves. Delega autenticación y autorización al backend principal, vuelve a consultar catálogo, limita tamaño/duración/concurrencia, utiliza rate limit, evita logs de transcripciones por defecto y prohíbe respuestas IA fuera del contrato. CORS debe contener solo el origen publicado.

El modo remoto requiere confirmación humana y armado explícito. Si el WSS o el estado del dispositivo se pierde, se debe desarmar y no reintentar comandos automáticamente.
