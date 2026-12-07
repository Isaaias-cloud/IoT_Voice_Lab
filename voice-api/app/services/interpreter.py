import re

from fastapi import HTTPException

from ..catalog import ALLOWED_CODES
from ..schemas import Proposal, VoiceInterpretResponse


COMMAND_TERMS = {
    0: ("detente", "alto", "para", "detén", "deten", "stop"),
    1: ("avanza", "adelante", "avanzar"),
    2: ("izquierda",),
    3: ("retrocede", "atrás", "atras", "retroceder"),
    4: ("derecha",),
    5: ("ruido", "sonar", "suena"),
    6: ("velocidad",),
    8: ("luz",),
    9: ("pala", "izquierda"),
    10: ("pala", "derecha"),
    12: ("mira arriba", "mirar arriba", "arriba"),
    13: ("mira abajo", "mirar abajo", "abajo"),
}
NEGATION_RE = re.compile(r"\b(no|nunca|jamás|jamas|sin)\b", re.IGNORECASE)
MULTI_RE = re.compile(r"\b(y|luego|después|despues|también|tambien)\b|[,;]", re.IGNORECASE)


def _invalid(text: str) -> Proposal:
    return Proposal(valido=False, transcripcion=text[:500] or "Sin transcripción", codigo=None, duracion_ms=0)


def validate_proposal(raw: dict | Proposal, catalog, *, transcript_fallback: str = "") -> Proposal:
    try:
        proposal = raw if isinstance(raw, Proposal) else Proposal.model_validate(raw)
    except Exception as exc:
        raise HTTPException(status_code=502, detail="La respuesta del proveedor no cumple el contrato seguro.") from exc
    text = proposal.transcripcion.strip() or transcript_fallback.strip()
    if not text:
        return _invalid("Sin transcripción")
    if NEGATION_RE.search(text) or MULTI_RE.search(text):
        return _invalid(text)
    if not proposal.valido:
        if proposal.codigo is not None or proposal.duracion_ms != 0:
            return _invalid(text)
        return Proposal(valido=False, transcripcion=text, codigo=None, duracion_ms=0)
    if proposal.codigo not in ALLOWED_CODES or proposal.codigo in {7, 11}:
        return _invalid(text)
    catalog_item = next((item for item in catalog if item.codigo == proposal.codigo and item.activo), None)
    if catalog_item is None:
        return _invalid(text)
    duration = 0 if proposal.codigo == 0 else proposal.duracion_ms
    if proposal.codigo != 0 and not 250 <= duration <= 1500:
        duration = 1000
    return Proposal(valido=True, transcripcion=text, codigo=proposal.codigo, duracion_ms=duration)


def enrich(proposal: Proposal, provider: str, vehicle_id: int, catalog) -> VoiceInterpretResponse:
    item = next((entry for entry in catalog if entry.codigo == proposal.codigo), None) if proposal.codigo is not None else None
    return VoiceInterpretResponse(
        **proposal.model_dump(), provider=provider, vehicle_id=vehicle_id,
        id_comando=item.id_comando if item else None, comando=item.nombre if item else None,
    )
