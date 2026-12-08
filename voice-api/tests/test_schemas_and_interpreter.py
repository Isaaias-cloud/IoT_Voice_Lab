import pytest
from pydantic import ValidationError

from app.schemas import CatalogCommand, Proposal
from app.services.interpreter import validate_proposal


def catalog():
    return [CatalogCommand(id_comando=100 + code, id_vehiculo=1, codigo=code, nombre=name) for code, name in [(0, "DETENER"), (1, "AVANZAR"), (4, "GIRAR_DERECHA"), (8, "LUZ")]]


def test_proposal_is_strict_and_forbids_extra_fields():
    with pytest.raises(ValidationError):
        Proposal.model_validate({"valido": True, "transcripcion": "Avanza", "codigo": "1", "duracion_ms": 1000})
    with pytest.raises(ValidationError):
        Proposal.model_validate({"valido": True, "transcripcion": "Avanza", "codigo": 1, "duracion_ms": 1000, "extra": True})


def test_valid_proposal_resolves_and_normalizes_stop_duration():
    result = validate_proposal({"valido": True, "transcripcion": "Carrito, detente", "codigo": 0, "duracion_ms": 1000}, catalog())
    assert result.valido is True
    assert result.codigo == 0
    assert result.duracion_ms == 0


@pytest.mark.parametrize("text", ["Carrito, no avances", "Carrito, avanza y gira a la derecha", "Carrito, avanza, gira"])
def test_negation_and_multiple_orders_are_rejected(text):
    result = validate_proposal({"valido": True, "transcripcion": text, "codigo": 1, "duracion_ms": 1000}, catalog())
    assert result.valido is False
    assert result.codigo is None
    assert result.duracion_ms == 0


def test_blocked_or_unknown_code_is_rejected():
    result = validate_proposal({"valido": True, "transcripcion": "Carrito, demo", "codigo": 7, "duracion_ms": 1000}, catalog())
    assert result.valido is False


@pytest.mark.parametrize("text,code", [("Carrito, haz lo contrario de retroceder", 1), ("Carrito, deja de moverte", 0)])
def test_wake_word_allows_semantic_opposites_and_stop(text, code):
    result = validate_proposal({"valido": True, "transcripcion": text, "codigo": code, "duracion_ms": 1000}, catalog())
    assert result.valido is True
    assert result.codigo == code


def test_without_wake_word_is_rejected_even_when_code_is_valid():
    result = validate_proposal({"valido": True, "transcripcion": "Avanza", "codigo": 1, "duracion_ms": 1000}, catalog())
    assert result.valido is False
