"""Persist the patient's symptom description on triage sessions.

Revision ID: 0008_add_symptom_description
Revises: 0007_add_clinician_tier
"""
from typing import Sequence, Union

from alembic import op
import sqlalchemy as sa

revision: str = "0008_add_symptom_description"
down_revision: Union[str, Sequence[str], None] = "0007_add_clinician_tier"
branch_labels: Union[str, Sequence[str], None] = None
depends_on: Union[str, Sequence[str], None] = None


def upgrade() -> None:
    op.add_column(
        "triage_sessions",
        sa.Column("symptom_description", sa.Text(), nullable=True),
    )


def downgrade() -> None:
    op.drop_column("triage_sessions", "symptom_description")
