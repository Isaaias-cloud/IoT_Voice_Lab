from dataclasses import dataclass
import shutil
import subprocess

from fastapi import HTTPException, status


ALLOWED_MIME_TYPES = frozenset({
    "audio/webm", "audio/webm;codecs=opus", "audio/ogg", "audio/mp4",
    "audio/mpeg", "audio/wav", "audio/x-wav", "audio/flac", "audio/aac",
})


@dataclass(frozen=True)
class ValidatedAudio:
    data: bytes
    mime_type: str
    duration_seconds: float | None


def sniff_audio(data: bytes) -> bool:
    if data.startswith(b"\x1a\x45\xdf\xa3"):  # WebM/Matroska
        return True
    if data.startswith(b"OggS") or data.startswith(b"RIFF"):
        return True
    if len(data) >= 8 and data[4:8] == b"ftyp":  # MP4/M4A
        return True
    if data.startswith(b"ID3") or data[:2] in (b"\xff\xfb", b"\xff\xf3", b"\xff\xf2"):
        return True
    if data.startswith(b"fLaC"):
        return True
    return False


def _duration_with_ffprobe(data: bytes, settings) -> float | None:
    executable = shutil.which(settings.ffprobe_path)
    if not executable:
        return None
    try:
        result = subprocess.run(
            [executable, "-v", "error", "-show_entries", "format=duration", "-of", "default=noprint_wrappers=1:nokey=1", "-i", "pipe:0"],
            input=data, capture_output=True, timeout=4, check=False,
        )
        if result.returncode != 0:
            raise ValueError("ffprobe rejected the audio")
        value = float(result.stdout.decode("ascii", errors="ignore").strip())
        return value if value >= 0 else None
    except (OSError, ValueError, subprocess.SubprocessError):
        raise HTTPException(status_code=status.HTTP_400_BAD_REQUEST, detail="El audio no pudo validarse.")


def validate_audio(data: bytes, mime_type: str | None, settings) -> ValidatedAudio:
    if not data:
        raise HTTPException(status_code=400, detail="El audio está vacío.")
    if len(data) > settings.max_audio_bytes:
        raise HTTPException(status_code=413, detail="El audio supera el tamaño máximo permitido.")
    normalized_mime = (mime_type or "").split(";", 1)[0].strip().lower()
    if normalized_mime not in {item.split(";", 1)[0] for item in ALLOWED_MIME_TYPES}:
        raise HTTPException(status_code=415, detail="Formato de audio no permitido.")
    if not sniff_audio(data):
        raise HTTPException(status_code=400, detail="El contenido no parece ser un audio válido.")
    duration = _duration_with_ffprobe(data, settings)
    if duration is not None and duration > settings.max_audio_seconds:
        raise HTTPException(status_code=413, detail="La duración máxima es de 8 segundos.")
    return ValidatedAudio(data=data, mime_type=normalized_mime, duration_seconds=duration)
