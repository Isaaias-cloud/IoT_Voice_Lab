# Inventario de APIs auditadas

Fuente primaria local: `Proyecto_carrito/python-apis/app`, revisión de solo lectura del 2026-12-07. La URL remota no resolvió DNS; la validación de producción está pendiente.

| Método | Ruta | Auth | Solicitud/respuesta | Utilidad Voice Lab | Escritura |
|---|---|---|---|---|---|
| GET | `/health` | No | estado/version | Indicador API | No |
| GET | `/health/db` | No | diagnóstico RDS | Indicador RDS | No |
| POST | `/auth/login` | No | email/password → tokens | Inicio de sesión | Sí: sesión |
| POST | `/auth/refresh` | Refresh | refresh_token → tokens | Renovación | Sí: sesión |
| POST | `/auth/logout` | Bearer | refresh opcional → 204 | Cierre | Sí: sesión |
| GET | `/auth/me` | Bearer | perfil y roles | Delegación JWT | No |
| GET | `/me/vehiculos` | Bearer | lista de asignaciones | Autorización | No |
| GET | `/comandos/vehiculo/{id}` | Bearer | catálogo real | Resolver código/id | No |
| GET | `/estado/vehiculo/{id}` | Bearer | estado actual | Diagnóstico | No |
| GET | `/vehiculos/{id}/historial` | Bearer | últimos 10 movimientos | Registro | No |
| POST | `/vehiculos/{id}/comando` | Bearer | `id_comando`, `conectado`, `origen`, `id_ejecucion` opcional → 201 | Envío tras confirmación | Sí: estado/historial/WSS |
| PUT | `/estado/vehiculo/{id}` | Bearer | `id_comando`, `conectado` | No usar en Voice Lab | Sí |
| WS | `/ws/vehiculo/{id}?token=` | JWT query | eventos autenticados | Observación WSS | Publicación observable |

El código fuente también contiene CRUD administrativos, demos, invitados y configuración de movimientos. Son rutas añadidas o administrativas y no se usan en esta práctica. No se inventa aquí un conteo de “21 APIs” sin comparar el despliegue real.
