-- Migration 003: revoke AI consent that may have been accepted implicitly.
-- Apply explicitly before enabling external LLM processing in production.

UPDATE users
SET consent_ai_processing = FALSE
WHERE consent_ai_processing IS DISTINCT FROM FALSE;
