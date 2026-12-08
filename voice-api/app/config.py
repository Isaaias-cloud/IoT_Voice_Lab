from functools import lru_cache
import os

from pydantic import BaseModel, Field


class Settings(BaseModel):
    iot_api_base_url: str = "https://api-iot-26.duckdns.org"
    gemini_api_key: str = ""
    gemini_model: str = "gemini-2.5-flash"
    groq_api_key: str = ""
    groq_transcription_model: str = "whisper-large-v3-turbo"
    groq_chat_model: str = "openai/gpt-oss-20b"
    cors_origins: list[str] = Field(default_factory=lambda: ["https://isaaias-cloud.github.io"])
    max_audio_bytes: int = 2_097_152
    max_audio_seconds: int = 8
    max_text_chars: int = 500
    provider_timeout_seconds: float = 30
    rate_limit_per_minute: int = 6
    max_concurrent_interpretations: int = 2
    ffprobe_path: str = "ffprobe"

    @classmethod
    def from_env(cls) -> "Settings":
        origins = os.getenv("CORS_ORIGINS", "https://isaaias-cloud.github.io")
        return cls(
            iot_api_base_url=os.getenv("IOT_API_BASE_URL", cls.model_fields["iot_api_base_url"].default),
            gemini_api_key=os.getenv("GEMINI_API_KEY", ""),
            gemini_model=os.getenv("GEMINI_MODEL", cls.model_fields["gemini_model"].default),
            groq_api_key=os.getenv("GROQ_API_KEY", ""),
            groq_transcription_model=os.getenv("GROQ_TRANSCRIPTION_MODEL", cls.model_fields["groq_transcription_model"].default),
            groq_chat_model=os.getenv("GROQ_CHAT_MODEL", cls.model_fields["groq_chat_model"].default),
            cors_origins=[item.strip() for item in origins.split(",") if item.strip()],
            max_audio_bytes=int(os.getenv("MAX_AUDIO_BYTES", "2097152")),
            max_audio_seconds=int(os.getenv("MAX_AUDIO_SECONDS", "8")),
            max_text_chars=int(os.getenv("MAX_TEXT_CHARS", "500")),
            provider_timeout_seconds=float(os.getenv("PROVIDER_TIMEOUT_SECONDS", "30")),
            rate_limit_per_minute=int(os.getenv("RATE_LIMIT_PER_MINUTE", "6")),
            max_concurrent_interpretations=int(os.getenv("MAX_CONCURRENT_INTERPRETATIONS", "2")),
            ffprobe_path=os.getenv("FFPROBE_PATH", "ffprobe"),
        )


@lru_cache(maxsize=1)
def get_settings() -> Settings:
    return Settings.from_env()
