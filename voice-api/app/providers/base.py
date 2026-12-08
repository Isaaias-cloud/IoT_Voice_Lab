from typing import Protocol

from ..schemas import Proposal


class ProviderError(RuntimeError):
    """Error sanitizable de un proveedor externo."""


class ProviderNotConfigured(ProviderError):
    pass


class ProviderAdapter(Protocol):
    async def interpret(self, audio: bytes, mime_type: str, catalog: list) -> Proposal: ...
    async def interpret_text(self, text: str, catalog: list) -> Proposal: ...
