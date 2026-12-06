import pytest
from pydantic import ValidationError

from backend.app.schemas.vitals import VitalSignCreate


def test_valid_blood_pressure():
    vital = VitalSignCreate(type="blood_pressure", value="120/80", unit="mmHg")

    assert vital.value == "120/80"


@pytest.mark.parametrize("value", ["120", "normal", "120/"])
def test_invalid_blood_pressure(value):
    with pytest.raises(ValidationError):
        VitalSignCreate(type="blood_pressure", value=value, unit="mmHg")


@pytest.mark.parametrize("value", ["normal", "abc"])
def test_invalid_numeric_vital(value):
    with pytest.raises(ValidationError):
        VitalSignCreate(type="glucose", value=value, unit="mg/dL")
