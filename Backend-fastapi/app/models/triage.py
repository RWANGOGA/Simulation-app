from datetime import datetime, timezone
from sqlalchemy import Column, Integer, String, Float, DateTime, Text, ForeignKey
from sqlalchemy.dialects.postgresql import JSONB
from app.core.database import Base

class TriageSession(Base):
    __tablename__ = "triage_sessions"
    id = Column(Integer, primary_key=True, index=True)
    patient_id = Column(Integer, ForeignKey("patients.id"), nullable=True)
    visit_id = Column(String, nullable=True, index=True)
    body_region = Column(String, index=True)
    pain_type = Column(String)
    severity = Column(Integer)
    heart_rate = Column(Float, nullable=True)
    # Retired: no code path reads or writes this any more (the API schema, the
    # score, the offline engine and the app's cache all dropped it). The column
    # stays so the values recorded on older visits are not destroyed and so the
    # model keeps matching the shipped schema; new rows leave it NULL.
    spo2 = Column(Float, nullable=True)
    direction = Column(String, nullable=True)
    depth = Column(String, nullable=True)
    risk_score = Column(Float, nullable=True)
    shap_explanation = Column(Text, nullable=True)
    qr_payload_hash = Column(String, nullable=True)
    created_at = Column(DateTime, default=lambda: datetime.now(timezone.utc))
    status = Column(String, nullable=False, default="open", index=True)
    priority = Column(String, nullable=True)
    # The practitioner's own triage category, on the same scale as the tool's
    # derived tier (see triage_service.triage_tier). Stored, not derived, because
    # it is a human judgement: nothing may recompute it when a rule changes, and
    # without it the system holds no reference standard to agree or disagree with.
    clinician_tier = Column(String, nullable=True)
    actions_taken = Column(Text, nullable=True)
    clinical_notes = Column(Text, nullable=True)
    question_answers = Column(JSONB, nullable=True)
    expansion_behavior = Column(String, nullable=True)
    symptom_description = Column(Text, nullable=True)
    triggers = Column(Text, nullable=True)
    relievers = Column(Text, nullable=True)
    daily_limitations = Column(Text, nullable=True)
