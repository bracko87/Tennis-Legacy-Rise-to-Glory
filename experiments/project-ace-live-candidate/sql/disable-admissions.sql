-- Administrative rollback first step (only for a future approved installation):
-- drain Ace-owned matches; do not turn an already-played match into Legacy replay.
UPDATE ace_runtime_private.live_control SET admission_enabled=false WHERE id;
