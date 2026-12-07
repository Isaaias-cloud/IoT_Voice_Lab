import asyncio
import json

from .base import ProviderError, ProviderNotConfigured
from ..schemas import Proposal


class GeminiAdapter:
    def __init__(self, settings):
        self.settings = settings

    async def interpret(self, audio: bytes, mime_type: str, catalog: list) -> Proposal:
        if not self.settings.gemini_api_key:
            raise ProviderNotConfigured("Gemini no está configurado.")
        return await asyncio.to_thread(self._interpret_sync, audio, mime_type, catalog)

    def _interpret_sync(self, audio: bytes, mime_type: str, catalog: list) -> Proposal:
        try:
            from google import genai
            from google.genai import types
            client = genai.Client(api_key=self.settings.gemini_api_key)
            catalog_text = ", ".join(f"{item.codigo}:{item.nombre}" for item in catalog)
            prompt = (
                "Interpreta una sola instrucción de control de excavadora IoT hablada en español. "
                "No ejecutes nada, no llames herramientas y no inventes códigos. "
                "Rechaza negaciones, ambigüedad, órdenes múltiples y solicitudes ajenas. "
                f"Catálogo permitido: {catalog_text}. Devuelve solo JSON con valido, transcripcion, codigo y duracion_ms. "
                "Usa duración 0 para DETENER o rechazo; para los demás usa entre 250 y 1500 ms."
            )
            response = client.models.generate_content(
                model=self.settings.gemini_model,
                contents=[types.Part.from_bytes(data=audio, mime_type=mime_type), prompt],
                config=types.GenerateContentConfig(
                    response_mime_type="application/json",
                    response_schema=Proposal.model_json_schema(),
                    temperature=0,
                ),
            )
            text = getattr(response, "text", None)
            if not text:
                raise ProviderError("Gemini no devolvió contenido.")
            return Proposal.model_validate(json.loads(text))
        except ProviderError:
            raise
        except Exception as exc:
            raise ProviderError("Gemini no pudo interpretar el audio.") from exc
