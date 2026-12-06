from datetime import datetime, date, timezone
from typing import Optional, Literal
from uuid import UUID
from pydantic import BaseModel, EmailStr, Field, field_validator, ConfigDict
import re

# ==============================================================================
# Modelos de Autenticación y Usuarios
# ==============================================================================
class UserBase(BaseModel):
    email: EmailStr
    full_name: str
    role: Literal["user", "admin", "professional"] = "user"

class UserCreate(UserBase):
    password: str = Field(..., min_length=8)
    consent_health_data: bool = True
    consent_professional_sharing: bool = False
    consent_ai_processing: bool = False

class UserResponse(UserBase):
    model_config = ConfigDict(from_attributes=True)

    id: UUID
    is_active: bool
    created_at: datetime

class TokenResponse(BaseModel):
    access_token: str
    token_type: str = "bearer"
    expires_in: int
    user: UserResponse

# ==============================================================================
# Modelos de Registro de Salud (Vitals)
# ==============================================================================
class VitalSignCreate(BaseModel):
    type: Literal["blood_pressure", "glucose", "heart_rate", "weight", "temperature", "symptom"]
    value: str
    unit: str
    notes: Optional[str] = None
    recorded_at: Optional[datetime] = Field(default_factory=lambda: datetime.now(timezone.utc))

    @field_validator("value")
    @classmethod
    def validate_vital_value(cls, v: str, info):
        vital_type = info.data.get("type")
        if vital_type == "blood_pressure":
            # Requiere formato estricto PAS/PAD, ej: 120/80
            if not re.match(r"^\d{2,3}/\d{2,3}$", v):
                raise ValueError("La presión arterial debe tener el formato sistólica/diastólica (ej. 120/80)")
        elif vital_type in ("glucose", "heart_rate", "weight", "temperature"):
            try:
                float(v)
            except ValueError:
                raise ValueError(f"El valor de {vital_type} debe ser numérico")
        return v

class VitalSignResponse(VitalSignCreate):
    model_config = ConfigDict(from_attributes=True)

    id: UUID
    user_id: UUID
    created_at: datetime

# ==============================================================================
# Modelos de Registro de Gastos (Expenses)
# ==============================================================================
class ExpenseCreate(BaseModel):
    amount: float = Field(..., gt=0)
    currency: str = Field(default="USD", max_length=3)
    category: Literal["alimentos", "transporte", "salud", "ocio", "vivienda", "servicios", "general"] = "general"
    description: Optional[str] = None
    expense_date: Optional[date] = Field(default_factory=date.today)

class ExpenseResponse(ExpenseCreate):
    model_config = ConfigDict(from_attributes=True)

    id: UUID
    user_id: UUID
    created_at: datetime

# ==============================================================================
# Evaluación de Riesgo Psicológico y Reportes (Agente Bienestar)
# ==============================================================================
class PsychologicalRiskAssessment(BaseModel):
    risk_level: Literal[0, 1, 2, 3]  # 0: Cotidiano, 1: Leve, 2: Derivación, 3: Crisis
    trigger_detected: bool
    summary_clinical: str
    recommended_action: str
    requires_professional_alert: bool

class ReportSecureViewResponse(BaseModel):
    report_id: UUID
    patient_name: str
    risk_level: int
    summary_text: str
    created_at: datetime
    expires_at: datetime
    access_count: int
    is_valid: bool

# ==============================================================================
# Chat y Orquestación LangGraph
# ==============================================================================
class ChatMessageRequest(BaseModel):
    message: str = Field(..., min_length=1, max_length=4000)
    conversation_id: Optional[UUID] = None

class ChatMessageResponse(BaseModel):
    conversation_id: UUID
    active_agent: Literal["director", "health", "wellness_rag", "music", "emergency"]
    reply: str
    structured_action: Optional[dict] = None
