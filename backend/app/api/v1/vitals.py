from typing import Optional
from fastapi import APIRouter, Depends, HTTPException, status, Query
from sqlalchemy.ext.asyncio import AsyncSession
from sqlalchemy import select, desc
from db.connection import get_db_session
from backend.app.core.deps import get_current_user
from backend.app.models.user import User
from backend.app.models.vital import VitalSign
from backend.app.schemas.vitals import VitalSignCreate, VitalSignResponse, VitalSignListResponse

router = APIRouter(prefix="/vitals", tags=["Signos Vitales"])


@router.get("", response_model=VitalSignListResponse)
async def list_vitals(
    type: Optional[str] = Query(None, description="Filtrar por tipo de signo vital"),
    limit: int = Query(50, ge=1, le=200, description="Límite de resultados"),
    offset: int = Query(0, ge=0, description="Offset para paginación"),
    current_user: User = Depends(get_current_user),
    db: AsyncSession = Depends(get_db_session)
):
    """
    Lista los signos vitales del usuario autenticado.
    
    - **type**: Filtrar por tipo (blood_pressure, glucose, heart_rate, weight, temperature, symptom)
    - **limit**: Máximo resultados (1-200)
    - **offset**: Paginación
    """
    query = select(VitalSign).where(VitalSign.user_id == current_user.id)
    
    if type:
        query = query.where(VitalSign.type == type)
    
    query = query.order_by(desc(VitalSign.recorded_at)).limit(limit).offset(offset)
    
    result = await db.execute(query)
    vitals = result.scalars().all()
    
    total_query = select(VitalSign).where(VitalSign.user_id == current_user.id)
    if type:
        total_query = total_query.where(VitalSign.type == type)
    total_result = await db.execute(total_query)
    total = len(total_result.scalars().all())
    
    return VitalSignListResponse(
        vitals=[VitalSignResponse.model_validate(v) for v in vitals],
        total=total,
        limit=limit,
        offset=offset
    )


@router.post("", response_model=VitalSignResponse, status_code=status.HTTP_201_CREATED)
async def create_vital(
    vital_data: VitalSignCreate,
    current_user: User = Depends(get_current_user),
    db: AsyncSession = Depends(get_db_session)
):
    """
    Registra un nuevo signo vital.
    
    Validaciones estrictas según tipo:
    - **blood_pressure**: Formato "PAS/PAD" (ej. "120/80")
    - **glucose**, **heart_rate**, **weight**, **temperature**: Valor numérico
    - **symptom**: Texto libre
    
    - **unit**: Unidad de medida (ej. "mmHg", "mg/dL", "bpm", "kg", "°C")
    """
    new_vital = VitalSign(
        user_id=current_user.id,
        type=vital_data.type,
        value=vital_data.value,
        unit=vital_data.unit,
        notes=vital_data.notes,
        recorded_at=vital_data.recorded_at
    )
    
    db.add(new_vital)
    await db.commit()
    await db.refresh(new_vital)
    
    return VitalSignResponse.model_validate(new_vital)