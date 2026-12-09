# IA-03.7.2.1 — Compatibilidad de `schemas.py` productivo

Fecha: 2026-12-08  
Alcance: diagnóstico local de solo lectura  
Backend candidato: `7c16fcd`  
Referencia productiva local: `production_reference/schemas.py`

## Dictamen

**COMPATIBLE SIN REEMPLAZAR `app/schemas.py` PRODUCTIVO.**

La única diferencia funcional es la presencia de dos modelos exclusivos de `demo_remote` en el candidato. Esos modelos no son usados por Voice AI ni por los routers registrados en producción. El paquete `deploy_voice_ia0365` no contiene `app/schemas.py`, por lo que puede desplegarse conservando el archivo productivo.

No se modificaron el backend, `schemas.py`, el paquete, AWS, RDS, GitHub ni hardware.

## SHA-256 y codificación

Las tres versiones Git contienen el mismo contenido de `app/schemas.py`; la extracción temporal conservó CRLF y no BOM.

| Versión | SHA-256 | Bytes | Finales |
|---|---|---:|---|
| Baseline `2744336` | `20474d06f69be865da70e4ceb424e583b4517e215000a05206c771eb45789d2d` | 17316 | CRLF, sin BOM |
| Integración `c1d7a84` | `20474d06f69be865da70e4ceb424e583b4517e215000a05206c771eb45789d2d` | 17316 | CRLF, sin BOM |
| Candidato `7c16fcd` | `20474d06f69be865da70e4ceb424e583b4517e215000a05206c771eb45789d2d` | 17316 | CRLF, sin BOM |
| Referencia productiva | `69354f0a8b793bd8716f1420772f8f3af582ce5fd00041a29b3bfa16e4aac618` | 16554 | CRLF, sin BOM |

La referencia productiva coincide con el SHA obtenido en EC2. La diferencia de longitud se explica por los modelos `demo_remote` ausentes.

## Diff exacto

```diff
 class ComandoEnviar(InputModel):
     """Body de POST /vehiculos/{id_vehiculo}/comando."""
 
     id_comando: int = Field(..., gt=0, description="ID del comando a ejecutar")
     conectado: bool = Field(..., description="Estado de conexión del vehículo")
     origen: str = Field("MANUAL", min_length=1, max_length=30, description="Origen del movimiento")
     id_ejecucion: str | None = Field(
         None, max_length=64, description="Token de la ejecución manual, obligatorio al renovar"
     )
 
 
+class RemoteDemoCommandRequest(InputModel):
+    """Solicitud de publicación efímera para la demostración remota."""
+
+    id_comando: int = Field(..., gt=0, description="ID del comando del catálogo autorizado")
+
+
+class RemoteDemoCommandResponse(BaseModel):
+    """Resultado de transporte; nunca representa entrega ni ejecución física."""
+
+    message: str
+    modo: Literal["DEMO_REMOTA"] = "DEMO_REMOTA"
+    id_vehiculo: int
+    id_comando: int
+    codigo: int
+    comando: str
+    estado_entrega: Literal["PUBLICADO_DEMO_REMOTA"] = "PUBLICADO_DEMO_REMOTA"
+    entregado: Literal[False] = False
+    ejecutado_fisico: Literal[False] = False
+    ack: Literal["NO_APLICA"] = "NO_APLICA"
+    clientes_publicados: int = Field(..., ge=0)
+
+
 class ComandoResponseMovimiento(OutputModel):
     message: str
     id_vehiculo: int
     id_comando: int
     conectado: bool
     origen: str
     entregado: bool | None = None
     id_ejecucion: str | None = None
```

No hay diferencias en imports, validadores, restricciones, valores predeterminados ni tipos de las clases compartidas. La comparación AST confirmó que el candidato solo agrega `RemoteDemoCommandRequest` y `RemoteDemoCommandResponse`.

## Dependencias afectadas

### Voice AI

`app/routers/voice.py` importa:

- `app.voice_ai.audio.validate_audio`.
- `app.voice_ai.providers.VoiceProviderError`.
- `app.voice_ai.rate_limit.VoiceRateLimiter`.
- `app.voice_ai.schemas.VoiceInterpretResponse`.
- `app.voice_ai.service.interpret`.

`app/voice_ai/audio.py`, `providers.py`, `rate_limit.py`, `schemas.py` y `service.py` no importan `app.schemas`.

Las dependencias transitivas de `service.py` son `app.repositories.auth`, `app.security` y `app.services`; ninguna importa `app.schemas` en el camino de Voice AI.

### Backend principal

`app/main.py` solo toma de `app.schemas` `DatabaseHealthResponse` y `DatabaseHealthErrorResponse`, ambas presentes sin cambios en la referencia productiva.

El único consumidor de los modelos ausentes es:

```text
app/routers/demo_remote.py
  -> RemoteDemoCommandRequest
  -> RemoteDemoCommandResponse
```

`demo_remote` permanece deliberadamente sin registrar en `7c16fcd`; no se reintrodujo ni se modificó.

## Pruebas con referencia temporal

Se creó una copia temporal del backend `7c16fcd`, se sustituyó únicamente su `app/schemas.py` por la referencia productiva y se ejecutaron pruebas sin credenciales reales.

| Prueba | Resultado |
|---|---:|
| Voice AI `tests/test_voice_ai_unit.py` | **10 passed** |
| Regresión pertinente excluyendo `tests/test_cv072b_remote_demo.py` | **170 passed, 43 skipped, 2 warnings** |
| Pruebas `demo_remote` sobre schemas productivo | No recolectables: faltan intencionalmente los dos modelos exclusivos |

La última observación es esperada y confirma la dependencia aislada de `demo_remote`; no afecta Voice AI ni los contratos registrados en producción.

## Comparación OpenAPI

Se generó OpenAPI en dos referencias temporales:

- Referencia: `production_reference/main.py` + `production_reference/schemas.py`.
- Candidato: `main.py` de `7c16fcd` + `schemas.py` productivo.

Resultado:

| Verificación | Resultado |
|---|---|
| Rutas referencia | 50 |
| Rutas candidato | 51 |
| Ruta añadida | `POST /voice/interpret` |
| Rutas eliminadas | Ninguna |
| Diferencias de métodos en rutas comunes | Ninguna |
| Contratos comunes exactos | Sí |
| Esquemas de seguridad | Iguales |
| `demo_remote` reintroducido | No |

## Recomendación

Conservar `app/schemas.py` productivo y no copiarlo desde el paquete. Desplegar únicamente los archivos Voice AI autorizados y `app/main.py` candidato, verificando previamente sus hashes y manteniendo intactos los cinco archivos de dependencia que coincidieron en EC2.

La ruta segura de integración es:

```text
schemas.py productivo
+ main.py candidato
+ app/routers/voice.py
+ app/voice_ai/*
+ dependencias y configuración ya validadas
```

No se requiere modificar ni reemplazar `schemas.py` para habilitar Voice AI.

## Estado final

Diagnóstico completado. No se aplicaron cambios funcionales, no se regeneró `deploy_voice_ia0365`, no se escribieron archivos productivos y no se ejecutaron despliegues.
