import uuid
from datetime import datetime, timezone
from sqlalchemy import String, Text, DateTime, CheckConstraint, Index, ForeignKey
from sqlalchemy.dialects.postgresql import UUID
from sqlalchemy.orm import Mapped, mapped_column, relationship
from backend.app.db.base import Base


class VitalSign(Base):
    """Registro estructurado de signos vitales y salud."""
    __tablename__ = "vitals"

    id: Mapped[uuid.UUID] = mapped_column(
        UUID(as_uuid=True),
        primary_key=True,
        default=uuid.uuid4
    )
    user_id: Mapped[uuid.UUID] = mapped_column(
        UUID(as_uuid=True),
        ForeignKey("users.id", ondelete="CASCADE"),
        nullable=False,
        index=True
    )
    type: Mapped[str] = mapped_column(
        String(50),
        nullable=False
    )
    value: Mapped[str] = mapped_column(String(100), nullable=False)
    unit: Mapped[str] = mapped_column(String(50), nullable=False)
    notes: Mapped[str | None] = mapped_column(Text, nullable=True)
    recorded_at: Mapped[datetime] = mapped_column(
        DateTime(timezone=True),
        default=lambda: datetime.now(timezone.utc),
        nullable=False
    )
    created_at: Mapped[datetime] = mapped_column(
        DateTime(timezone=True),
        default=lambda: datetime.now(timezone.utc),
        nullable=False
    )

    # Relación
    user: Mapped["User"] = relationship("User", back_populates="vitals")

    __table_args__ = (
        CheckConstraint(
            "type IN ('blood_pressure', 'glucose', 'heart_rate', 'weight', 'temperature', 'symptom')",
            name="ck_vitals_type"
        ),
        Index("idx_vitals_user_type_date", "user_id", "type", "recorded_at"),
    )

    def __repr__(self) -> str:
        return f"<VitalSign(id={self.id}, user_id={self.user_id}, type={self.type}, value={self.value})>"