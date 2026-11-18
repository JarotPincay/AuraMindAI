from fastapi.testclient import TestClient
from backend.app.main import app

client = TestClient(app)

def test_health_check_returns_200():
    """Verifica que el endpoint de monitoreo /health responda correctamente."""
    response = client.get("/health")
    assert response.status_code == 200
    data = response.json()
    assert data["status"] == "ok"
    assert data["service"] == "auramind-backend"
    assert "environment" in data
