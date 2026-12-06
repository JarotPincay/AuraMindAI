from fastapi import APIRouter, Depends, HTTPException, status
from sqlalchemy.ext.asyncio import AsyncSession
from sqlalchemy import select
from db.connection import get_db_session
from backend.app.core.deps import get_current_user
from backend.app.core.security import verify_password, get_password_hash, create_access_token
from backend.app.models.user import User
from backend.app.schemas.auth import (
    AiProcessingConsentResponse,
    AiProcessingConsentUpdate,
    UserCreate,
    UserLogin,
    TokenResponse,
)

router = APIRouter(prefix="/auth", tags=["Autenticación"])


@router.post("/register", response_model=TokenResponse, status_code=status.HTTP_201_CREATED)
async def register(user_data: UserCreate, db: AsyncSession = Depends(get_db_session)):
    """
    Registra un nuevo usuario y devuelve token de acceso.
    
    - **email**: Correo electrónico único
    - **password**: Mínimo 8 caracteres
    - **full_name**: Nombre completo
    - **consent_health_data**: Consentimiento para datos de salud (LOPDP Ecuador)
    - **consent_professional_sharing**: Consentimiento para compartir con profesionales
    - **consent_ai_processing**: Consentimiento para procesamiento por IA
    """
    # Verificar si el email ya existe
    result = await db.execute(select(User).where(User.email == user_data.email))
    existing_user = result.scalar_one_or_none()
    
    if existing_user:
        raise HTTPException(
            status_code=status.HTTP_409_CONFLICT,
            detail="El correo electrónico ya está registrado"
        )
    
    # Crear nuevo usuario
    hashed_password = get_password_hash(user_data.password)
    new_user = User(
        email=user_data.email,
        password_hash=hashed_password,
        full_name=user_data.full_name,
        consent_health_data=user_data.consent_health_data,
        consent_professional_sharing=user_data.consent_professional_sharing,
        consent_ai_processing=user_data.consent_ai_processing,
    )
    
    db.add(new_user)
    await db.commit()
    await db.refresh(new_user)
    
    # Generar token de acceso
    access_token = create_access_token(new_user.id)
    
    return TokenResponse(
        access_token=access_token,
        token_type="bearer",
        expires_in=60 * 24 * 7,  # 7 días en segundos
        user=new_user
    )


@router.post("/login", response_model=TokenResponse)
async def login(credentials: UserLogin, db: AsyncSession = Depends(get_db_session)):
    """
    Inicia sesión y devuelve token de acceso JWT.
    
    - **email**: Correo electrónico registrado
    - **password**: Contraseña del usuario
    """
    result = await db.execute(select(User).where(User.email == credentials.email))
    user = result.scalar_one_or_none()
    
    if not user or not verify_password(credentials.password, user.password_hash):
        raise HTTPException(
            status_code=status.HTTP_401_UNAUTHORIZED,
            detail="Credenciales inválidas",
            headers={"WWW-Authenticate": "Bearer"},
        )
    
    if not user.is_active:
        raise HTTPException(
            status_code=status.HTTP_403_FORBIDDEN,
            detail="Cuenta desactivada"
        )
    
    access_token = create_access_token(user.id)
    
    return TokenResponse(
        access_token=access_token,
        token_type="bearer",
        expires_in=60 * 24 * 7,
        user=user
    )


@router.post("/consent", response_model=AiProcessingConsentResponse)
async def update_ai_processing_consent(
    request: AiProcessingConsentUpdate,
    current_user: User = Depends(get_current_user),
    db: AsyncSession = Depends(get_db_session),
):
    current_user.consent_ai_processing = request.consent_ai_processing
    await db.commit()
    return AiProcessingConsentResponse(
        consent_ai_processing=current_user.consent_ai_processing,
    )