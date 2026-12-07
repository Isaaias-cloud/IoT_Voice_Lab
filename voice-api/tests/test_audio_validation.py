import pytest

from app.audio_validation import validate_audio
from app.config import Settings


def settings():
    return Settings(max_audio_bytes=10, max_audio_seconds=8)


def test_rejects_empty_and_oversized_audio():
    with pytest.raises(Exception):
        validate_audio(b"", "audio/webm", settings())
    with pytest.raises(Exception):
        validate_audio(b"\x1a\x45\xdf\xa3" + b"x" * 10, "audio/webm", settings())


def test_rejects_fake_mime_content():
    with pytest.raises(Exception):
        validate_audio(b"not audio", "audio/webm", Settings())


def test_accepts_known_container_signature():
    result = validate_audio(b"OggS" + b"x", "audio/ogg", Settings(ffprobe_path="missing-ffprobe-for-unit-test"))
    assert result.mime_type == "audio/ogg"
