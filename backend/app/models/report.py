import uuid
from datetime import datetime, timezone
from sqlalchemy import String, Text, DateTime, Integer, Index, ForeignKey, CheckConstraint
from sqlalchemy.dialects.postgresql import UUID
from sqlalchemy.orm import Mapped, mapped_column, relationship
from backend.app.db.base import Base


class Report(Base):
    """Reporte clínico cifrado con token de acceso temporal."""
    __tablename__ = "reports"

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
    risk_level: Mapped[int] = mapped_column(Integer, nullable=False)
    summary_encrypted: Mapped[str] = mapped_column(Text, nullable=False)
    signed_token: Mapped[str] = mapped_column(String(255), unique=True, nullable=False, index=True)
    expires_at: Mapped[datetime] = mapped_column(DateTime(timezone=True), nullable=False)
    access_count: Mapped[int] = mapped_column(Integer, default=0, nullable=False)
    max_access: Mapped[int] = mapped_column(Integer, default=3, nullable=False)
    created_at: Mapped[datetime] = mapped_column(
        DateTime(timezone=True),
        default=lambda: datetime.now(timezone.utc),
        nullable=False
    )

    # Relación
    user: Mapped["User"] = relationship("User", back_populates="reports")

    __table_args__ = (
        CheckConstraint("risk_level BETWEEN 0 AND 3", name="ck_reports_risk_level"),
        Index("idx_reports_token", "signed_token"),
    )

    def __repr__(self) -> str:
        return f"<Report(id={self.id}, user_id={self.user_id}, risk_level={self.risk_level})>"