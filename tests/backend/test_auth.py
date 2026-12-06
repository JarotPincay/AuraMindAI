import uuid
from types import SimpleNamespace

from fastapi.testclient import TestClient

from backend.app.core.security import (
    create_access_token,
    decode_access_token,
    get_password_hash,
    verify_password,
)
from backend.app.core.deps import get_current_user
from backend.app.schemas.auth import UserCreate
from db.connection import get_db_session
from backend.app.main import app


def test_password_hash_and_verification():
    password_hash = get_password_hash("Password123")

    assert password_hash != "Password123"
    assert verify_password("Password123", password_hash)
    assert not verify_password("incorrecta", password_hash)


def test_access_token_round_trip():
    user_id = uuid.uuid4()

    token = create_access_token(user_id)

    assert decode_access_token(token) == user_id
    assert decode_access_token("token-manipulado") is None


def test_ai_processing_consent_defaults_to_opt_out():
    user = UserCreate(
        email="prueba@example.org",
        full_name="Usuario de prueba",
        password="password123",
    )

    assert user.consent_ai_processing is False


def test_user_ai_consent_can_be_accepted_and_revoked():
    user = SimpleNamespace(consent_ai_processing=False)

    class FakeSession:
        commits = 0

        async def commit(self):
            self.commits += 1

    session = FakeSession()
    app.dependency_overrides[get_current_user] = lambda: user
    app.dependency_overrides[get_db_session] = lambda: session
    try:
        client = TestClient(app)
        accepted = client.post(
            "/api/v1/auth/consent",
            json={"consent_ai_processing": True},
        )
        revoked = client.post(
            "/api/v1/auth/consent",
            json={"consent_ai_processing": False},
        )
    finally:
        app.dependency_overrides.clear()

    assert accepted.status_code == 200
    assert accepted.json()["consent_ai_processing"] is True
    assert revoked.status_code == 200
    assert revoked.json()["consent_ai_processing"] is False
    assert session.commits == 2
