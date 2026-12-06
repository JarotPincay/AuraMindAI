from fastapi import APIRouter, Depends, Query, status
from sqlalchemy import desc, func, select
from sqlalchemy.ext.asyncio import AsyncSession

from db.connection import get_db_session
from backend.app.core.deps import get_current_user
from backend.app.models.expense import Expense
from backend.app.models.user import User
from backend.app.schemas.expenses import (
    ExpenseCategory,
    ExpenseCreate,
    ExpenseListResponse,
    ExpenseResponse,
)

router = APIRouter(prefix="/expenses", tags=["Gastos"])


@router.get("", response_model=ExpenseListResponse)
async def list_expenses(
    category: ExpenseCategory | None = Query(None),
    limit: int = Query(50, ge=1, le=200),
    offset: int = Query(0, ge=0),
    current_user: User = Depends(get_current_user),
    db: AsyncSession = Depends(get_db_session),
):
    filters = [Expense.user_id == current_user.id]
    if category is not None:
        filters.append(Expense.category == category)

    result = await db.execute(
        select(Expense)
        .where(*filters)
        .order_by(desc(Expense.expense_date), desc(Expense.created_at))
        .limit(limit)
        .offset(offset)
    )
    count_result = await db.execute(
        select(func.count()).select_from(Expense).where(*filters)
    )

    return ExpenseListResponse(
        expenses=[ExpenseResponse.model_validate(expense) for expense in result.scalars().all()],
        total=count_result.scalar_one(),
        limit=limit,
        offset=offset,
    )


@router.post("", response_model=ExpenseResponse, status_code=status.HTTP_201_CREATED)
async def create_expense(
    expense_data: ExpenseCreate,
    current_user: User = Depends(get_current_user),
    db: AsyncSession = Depends(get_db_session),
):
    expense = Expense(
        user_id=current_user.id,
        amount=expense_data.amount,
        currency=expense_data.currency,
        category=expense_data.category,
        description=expense_data.description,
        expense_date=expense_data.expense_date,
    )
    db.add(expense)
    await db.commit()
    await db.refresh(expense)
    return ExpenseResponse.model_validate(expense)
