from typing import Annotated

from pydantic import BaseModel, ConfigDict, Field, StrictBool, StrictInt, StrictStr


class StrictModel(BaseModel):
    model_config = ConfigDict(extra="forbid", strict=True)


class Proposal(StrictModel):
    valido: StrictBool
    transcripcion: Annotated[StrictStr, Field(min_length=1, max_length=500)]
    codigo: StrictInt | None
    duracion_ms: Annotated[StrictInt, Field(ge=0, le=1500)]


class CatalogCommand(StrictModel):
    id_comando: Annotated[StrictInt, Field(gt=0)]
    id_vehiculo: Annotated[StrictInt, Field(gt=0)]
    codigo: Annotated[StrictInt, Field(ge=0, le=13)]
    nombre: Annotated[StrictStr, Field(min_length=1, max_length=100)]
    activo: StrictBool = True


class AuthorizedVehicle(StrictModel):
    id_vehiculo: Annotated[StrictInt, Field(gt=0)]
    vehiculo_nombre: Annotated[StrictStr, Field(min_length=1, max_length=160)]


class VoiceInterpretResponse(Proposal):
    provider: Annotated[StrictStr, Field(pattern="^(gemini|groq)$")]
    vehicle_id: Annotated[StrictInt, Field(gt=0)]
    id_comando: StrictInt | None
    comando: StrictStr | None


class HealthResponse(StrictModel):
    status: StrictStr = "ok"
    service: StrictStr = "voice-api"
