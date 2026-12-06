from pydantic import BaseModel, EmailStr, Field, ConfigDict
from uuid import UUID
from datetime import datetime
from typing import Optional
from backend.app.models.user import User as UserModel


class UserBase(BaseModel):
    email: EmailStr
    full_name: str


class UserCreate(UserBase):
    password: str = Field(..., min_length=8)
    consent_health_data: bool = True
    consent_professional_sharing: bool = False
    consent_ai_processing: bool = False


class UserLogin(BaseModel):
    email: EmailStr
    password: str


class AiProcessingConsentUpdate(BaseModel):
    consent_ai_processing: bool


class AiProcessingConsentResponse(BaseModel):
    consent_ai_processing: bool


class UserResponse(UserBase):
    model_config = ConfigDict(from_attributes=True)
    
    id: UUID
    is_active: bool
    role: str
    created_at: datetime
    consent_health_data: bool
    consent_professional_sharing: bool
    consent_ai_processing: bool


class TokenResponse(BaseModel):
    access_token: str
    token_type: str = "bearer"
    expires_in: int
    user: UserResponse