# Inventario de dependencias IA-03.6.5

Los hashes son del backend local actualizado. Los valores de `.env` no se leen ni se incluyen.

| Ruta relativa | Motivo de verificación |
|---|---|
| `app/config.py` | Variables de Voice AI, límites, timeout, rate limit y FFprobe. |
| `app/routers/voice.py` | `Form`, `File`, autenticación, rate limit y endpoint. |
| `app/voice_ai/__init__.py` | Paquete Voice AI. |
| `app/voice_ai/audio.py` | Validación de formatos, tamaño, duración y FFprobe. |
| `app/voice_ai/providers.py` | Adaptadores REST Gemini/Groq; no se ejecutan llamadas en esta fase. |
| `app/voice_ai/rate_limit.py` | Límite por identidad. |
| `app/voice_ai/schemas.py` | Modelos Pydantic estrictos. |
| `app/voice_ai/service.py` | Autorización, catálogo y validación semántica. |
| `app/security.py` | `AuthContext`, autenticación y autorización de vehículo. |
| `app/repositories/auth.py` | Catálogo autorizado de comandos. |
| `app/services.py` | Lectura de catálogo por stored procedure. |
| `app/log_redaction.py` | Redacción centralizada conservada por `main.py`. |
| `app/database.py` | Dependencia de salud DB y servicios. |
| `app/schemas.py` | Respuestas health y tipos compartidos. |
| `requirements.txt` | `python-multipart>=0.0.9,<1`; versión prevista `0.0.34`. |

## Comando PowerShell de solo lectura para EC2

Ejecutar con el backend detenido o en una ventana controlada, sin leer `.env`:

```powershell
$backend = 'C:\python-apis'
$files = @(
  'app\config.py', 'app\routers\voice.py',
  'app\voice_ai\__init__.py', 'app\voice_ai\audio.py',
  'app\voice_ai\providers.py', 'app\voice_ai\rate_limit.py',
  'app\voice_ai\schemas.py', 'app\voice_ai\service.py',
  'app\security.py', 'app\repositories\auth.py',
  'app\services.py', 'app\log_redaction.py',
  'app\database.py', 'app\schemas.py', 'requirements.txt'
)
foreach ($relative in $files) {
  $path = Join-Path $backend $relative
  if (Test-Path -LiteralPath $path -PathType Leaf) {
    $hash = (Get-FileHash -LiteralPath $path -Algorithm SHA256).Hash.ToLowerInvariant()
    Write-Output "$relative`t$hash"
  } else {
    Write-Output "$relative`tMISSING"
  }
}
```

El comando es de lectura y no muestra secretos.
