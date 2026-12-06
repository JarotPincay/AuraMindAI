from datetime import datetime, timezone
from typing import Optional, Literal, List
from uuid import UUID
from pydantic import BaseModel, Field, ConfigDict, field_validator
import re


class VitalSignCreate(BaseModel):
    type: Literal["blood_pressure", "glucose", "heart_rate", "weight", "temperature", "symptom"]
    value: str
    unit: str
    notes: Optional[str] = None
    recorded_at: Optional[datetime] = Field(default_factory=lambda: datetime.now(timezone.utc))

    @field_validator("value")
    @classmethod
    def validate_vital_value(cls, value: str, info) -> str:
        """Valida el valor según el tipo de signo vital."""
        vital_type = info.data.get("type")
        if vital_type == "blood_pressure":
            if not re.match(r"^\d{2,3}/\d{2,3}$", value):
                raise ValueError("La presión arterial debe tener el formato sistólica/diastólica (ej. 120/80)")
        elif vital_type in ("glucose", "heart_rate", "weight", "temperature"):
            try:
                float(value)
            except ValueError:
                raise ValueError(f"El valor de {vital_type} debe ser numérico")
        return value


class VitalSignResponse(BaseModel):
    model_config = ConfigDict(from_attributes=True)
    
    id: UUID
    user_id: UUID
    type: str
    value: str
    unit: str
    notes: Optional[str]
    recorded_at: datetime
    created_at: datetime


class VitalSignListResponse(BaseModel):
    vitals: List[VitalSignResponse]
    total: int
    limit: int
    offset: int