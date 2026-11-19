import pytest
import yaml
from pathlib import Path
from contracts.schemas_pydantic import (
    VitalSignCreate,
    PsychologicalRiskAssessment,
    ExpenseCreate,
    UserCreate
)

def test_openapi_yaml_is_valid():
    """Valida que openapi.yaml exista y tenga una estructura sintáctica correcta."""
    openapi_path = Path("contracts/openapi.yaml")
    assert openapi_path.exists(), "openapi.yaml no existe"
    
    with open(openapi_path, "r", encoding="utf-8") as f:
        data = yaml.safe_load(f)
        
    assert "openapi" in data
    assert "paths" in data
    assert "/health" in data["paths"]
    assert "/api/v1/auth/register" in data["paths"]
    assert "/api/v1/vitals" in data["paths"]
    assert "/api/v1/reports/{token}" in data["paths"]

def test_vital_sign_pydantic_validation():
    """Valida que el esquema de signos vitales valide estrictamente formatos clínicos."""
    # Presión arterial válida
    valid_bp = VitalSignCreate(type="blood_pressure", value="120/80", unit="mmHg")
    assert valid_bp.value == "120/80"

    # Presión arterial inválida (sin barra o texto libre)
    with pytest.raises(ValueError):
        VitalSignCreate(type="blood_pressure", value="120", unit="mmHg")

    with pytest.raises(ValueError):
        VitalSignCreate(type="blood_pressure", value="normal", unit="mmHg")

    # Glucosa válida e inválida
    valid_glucose = VitalSignCreate(type="glucose", value="95.5", unit="mg/dL")
    assert valid_glucose.value == "95.5"

    with pytest.raises(ValueError):
        VitalSignCreate(type="glucose", value="alta", unit="mg/dL")

def test_psychological_risk_levels():
    """Valida que los niveles de riesgo del agente de bienestar estén acotados a 0, 1, 2, 3."""
    valid_assessment = PsychologicalRiskAssessment(
        risk_level=2,
        trigger_detected=True,
        summary_clinical="Malestar persistente con signos de ansiedad.",
        recommended_action="Recomendar profesional clínico.",
        requires_professional_alert=True
    )
    assert valid_assessment.risk_level == 2

    # Nivel fuera de rango (ej. 4)
    with pytest.raises(ValueError):
        PsychologicalRiskAssessment(
            risk_level=4,  # Solo se permite 0, 1, 2, 3
            trigger_detected=True,
            summary_clinical="Error",
            recommended_action="Ninguna",
            requires_professional_alert=False
        )

def test_expense_validation():
    """Valida el esquema de registro de gastos."""
    valid_expense = ExpenseCreate(amount=12.50, category="alimentos", description="Almuerzo")
    assert valid_expense.amount == 12.50
    assert valid_expense.currency == "USD"

    # Gasto menor o igual a cero
    with pytest.raises(ValueError):
        ExpenseCreate(amount=-5.0, category="alimentos")
