import asyncio
import logging
from time import perf_counter

from fastapi import Depends, FastAPI, File, Form, HTTPException, UploadFile
from fastapi.middleware.cors import CORSMiddleware

from .audio_validation import validate_audio
from .auth import AuthContext, auth_context
from .catalog import get_authorized_catalog
from .config import get_settings
from .providers.base import ProviderError, ProviderNotConfigured
from .providers.gemini import GeminiAdapter
from .providers.groq import GroqAdapter
from .rate_limit import RateLimiter
from .schemas import HealthResponse, VoiceInterpretResponse
from .services.interpreter import enrich, validate_proposal

logging.basicConfig(level=logging.INFO, format="%(asctime)s %(levelname)s voice-api %(message)s")
logger = logging.getLogger("voice-api")
settings = get_settings()
app = FastAPI(title="IoT Voice Lab Voice API", version="0.1.0", description="Interpretación de voz autenticada; nunca ejecuta comandos.", docs_url="/voice/docs", openapi_url="/voice/openapi.json")
app.add_middleware(CORSMiddleware, allow_origins=settings.cors_origins, allow_methods=["GET", "POST", "OPTIONS"], allow_headers=["Authorization", "Content-Type", "Accept"], allow_credentials=False)
limiter = RateLimiter(settings.rate_limit_per_minute)
concurrency = asyncio.Semaphore(settings.max_concurrent_interpretations)


@app.get("/health", response_model=HealthResponse, tags=["Health"])
async def health() -> HealthResponse:
    return HealthResponse()


def _provider(name: str):
    normalized = name.strip().lower()
    if normalized == "gemini":
        return GeminiAdapter(settings)
    if normalized == "groq":
        return GroqAdapter(settings)
    raise HTTPException(status_code=422, detail="Proveedor desconocido; usa gemini o groq.")


@app.post("/voice/interpret", response_model=VoiceInterpretResponse, tags=["Voice"])
async def interpret_voice(
    audio: UploadFile | None = File(default=None),
    provider: str = Form(...),
    vehicle_id: int = Form(..., gt=0),
    text: str | None = Form(default=None),
    context: AuthContext = Depends(auth_context),
) -> VoiceInterpretResponse:
    await limiter.check(str(context.user.get("id_usuario", "unknown")))
    started = perf_counter()
    provider_adapter = _provider(provider)
    clean_text = text.strip() if text else ""
    has_audio = audio is not None
    has_text = bool(clean_text)
    if has_audio == has_text:
        raise HTTPException(status_code=400, detail="Envía exactamente una modalidad: audio o texto.")
    validated = None
    if has_audio:
        raw_audio = await audio.read(settings.max_audio_bytes + 1)
        validated = validate_audio(raw_audio, audio.content_type, settings)
    elif len(clean_text) > settings.max_text_chars:
        raise HTTPException(status_code=413, detail="La transcripción supera el límite permitido.")
    async with concurrency:
        try:
            catalog = await get_authorized_catalog(context, vehicle_id, settings)
            if validated is not None:
                operation = provider_adapter.interpret(validated.data, validated.mime_type, catalog)
            else:
                operation = provider_adapter.interpret_text(clean_text, catalog)
            proposal = await asyncio.wait_for(operation, timeout=settings.provider_timeout_seconds)
        except ProviderNotConfigured as exc:
            raise HTTPException(status_code=503, detail=str(exc)) from exc
        except ProviderError as exc:
            raise HTTPException(status_code=502, detail=str(exc)) from exc
        except asyncio.TimeoutError as exc:
            raise HTTPException(status_code=504, detail="El proveedor agotó el tiempo de respuesta.") from exc
    validated_proposal = validate_proposal(proposal, catalog, transcript_fallback=clean_text)
    result = enrich(validated_proposal, provider.strip().lower(), vehicle_id, catalog)
    logger.info("voice_interpret provider=%s vehicle_id=%s valid=%s latency_ms=%d", provider.strip().lower(), vehicle_id, result.valido, int((perf_counter() - started) * 1000))
    return result
