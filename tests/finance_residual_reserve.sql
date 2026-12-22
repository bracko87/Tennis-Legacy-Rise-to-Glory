BEGIN;
DO $migration$
DECLARE d text; revised text;
BEGIN
 SELECT pg_get_functiondef('private.tennis_recovery_rent_tick_v1(uuid,integer)'::regprocedure) INTO STRICT d;
 revised:=replace(d,'v_paid:=least(v_balance,s.residual_debt);','v_paid:=least(greatest(v_balance-s.monthly_rent,0),s.residual_debt);');
 IF revised=d AND position('greatest(v_balance-s.monthly_rent,0)' in d)=0 THEN RAISE EXCEPTION 'Rent worker source mismatch'; END IF;
 EXECUTE revised;
END $migration$;
COMMIT;