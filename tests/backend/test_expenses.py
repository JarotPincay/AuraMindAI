from datetime import date, datetime, timezone
from decimal import Decimal
from types import SimpleNamespace
from uuid import uuid4

import pytest
from fastapi.testclient import TestClient

from db.connection import get_db_session
from backend.app.core.deps import get_current_user
from backend.app.main import app
from backend.app.models.expense import Expense
from backend.app.schemas.expenses import ExpenseCreate


class FakeResult:
    def __init__(self, rows=None, total=None):
        self.rows = rows or []
        self.total = total

    def scalars(self):
        return self

    def all(self):
        return self.rows

    def scalar_one(self):
        return self.total


class FakeSession:
    def __init__(self, rows=None, total=0):
        self.rows = rows or []
        self.total = total
        self.added = None

    async def execute(self, query):
        if "count" in str(query).lower():
            return FakeResult(total=self.total)
        return FakeResult(rows=self.rows)

    def add(self, instance):
        self.added = instance

    async def commit(self):
        pass

    async def refresh(self, instance):
        instance.id = uuid4()
        instance.created_at = datetime.now(timezone.utc)


def test_expense_requires_positive_amount_and_valid_currency():
    with pytest.raises(ValueError):
        ExpenseCreate(amount=0)
    with pytest.raises(ValueError):
        ExpenseCreate(amount=10, currency="usd")

    expense = ExpenseCreate(amount="12.50")
    assert expense.amount == Decimal("12.50")
    assert expense.category == "general"


def test_expenses_endpoints_require_authentication():
    session = FakeSession()
    app.dependency_overrides[get_db_session] = lambda: session
    try:
        response = TestClient(app).get("/api/v1/expenses")
    finally:
        app.dependency_overrides.clear()

    assert response.status_code == 401


def test_create_and_list_expenses():
    user_id = uuid4()
    user = SimpleNamespace(id=user_id, is_active=True)
    expense = Expense(
        id=uuid4(),
        user_id=user_id,
        amount=Decimal("12.50"),
        currency="USD",
        category="alimentos",
        description="Compra",
        expense_date=date(2026, 12, 3),
        created_at=datetime.now(timezone.utc),
    )
    session = FakeSession(rows=[expense], total=1)
    app.dependency_overrides[get_current_user] = lambda: user
    app.dependency_overrides[get_db_session] = lambda: session
    client = TestClient(app)
    try:
        created = client.post(
            "/api/v1/expenses",
            json={"amount": "12.50", "category": "alimentos", "description": "Compra"},
        )
        listed = client.get("/api/v1/expenses?category=alimentos")
    finally:
        app.dependency_overrides.clear()

    assert created.status_code == 201
    assert created.json()["amount"] == "12.50"
    assert created.json()["user_id"] == str(user_id)
    assert listed.status_code == 200
    assert listed.json()["total"] == 1
    assert listed.json()["expenses"][0]["category"] == "alimentos"
    assert session.added.user_id == user_id
