-- Review only. No activation or scheduling.
CREATE OR REPLACE FUNCTION private.tennis_recovery_bankruptcy_v1(p_player uuid,p_day integer,p_monthly_rent bigint)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path=''
AS $f$
DECLARE a record; s record; v_balance bigint; v_debt bigint; v_paid bigint; v_price bigint; v_tx jsonb;
BEGIN
 IF NOT coalesce((SELECT enabled FROM private.tennis_financial_recovery_control_v1 WHERE id),false) THEN RETURN jsonb_build_object('status','disabled'); END IF;
 IF p_monthly_rent<=0 THEN RAISE EXCEPTION 'Invalid rent'; END IF;
 SELECT balance INTO STRICT v_balance FROM public.player_career_finance_accounts WHERE player_id=p_player FOR UPDATE;
 SELECT * INTO STRICT s FROM private.tennis_financial_recovery_state_v1 WHERE player_id=p_player FOR UPDATE;
 IF s.bankruptcy_day IS NOT NULL THEN RETURN jsonb_build_object('status','already_bankrupt'); END IF;
 IF NOT EXISTS(SELECT 1 FROM private.tennis_emergency_loans_v1 WHERE player_id=p_player AND loan_no=3 AND status='active' AND p_day>=greatest(issued_day+(installments_paid+1)*7,coalesce(last_installment_day+7,issued_day+7)) AND v_balance<least(2000,principal_remaining)+least(500,interest_remaining)) THEN RETURN jsonb_build_object('status','not_eligible'); END IF;
 -- Fail closed on locked property or pending sale; never bypass existing sale protections.
 IF EXISTS(SELECT 1 FROM public.private_life_player_assets pa JOIN public.private_life_asset_catalog c ON c.code=pa.catalog_code WHERE pa.player_id=p_player AND pa.sold_absolute_day IS NULL AND c.category IN ('apartment','house_villa') AND pa.trade_locked) OR EXISTS(SELECT 1 FROM public.private_life_asset_sale_listings WHERE player_id=p_player AND status='pending') THEN RAISE EXCEPTION 'Bankruptcy requires resolution of locked assets or pending sales'; END IF;
 UPDATE private.tennis_financial_recovery_state_v1 SET bankruptcy_day=p_day,renting_since_day=p_day,monthly_rent=p_monthly_rent,updated_at=now() WHERE player_id=p_player;
 UPDATE public.player_lifestyle_state SET active_residence_asset_id=NULL,pending_residence_asset_id=NULL,pending_effective_absolute_day=NULL,last_relocation_absolute_day=p_day,updated_at=now() WHERE player_id=p_player;
 FOR a IN SELECT x.id FROM public.private_life_player_assets x JOIN public.private_life_asset_catalog c ON c.code=x.catalog_code WHERE x.player_id=p_player AND x.sold_absolute_day IS NULL AND c.category IN ('apartment','house_villa') ORDER BY x.id FOR UPDATE OF x LOOP
   v_price:=public.private_life_owned_asset_market_value_v2(a.id,p_day);
   IF v_price IS NULL OR v_price<=0 THEN RAISE EXCEPTION 'Invalid property valuation'; END IF;
   v_tx:=private.tennis_recovery_post_v1(p_player,v_price,'bankruptcy_property_sale','property:'||a.id,p_day,jsonb_build_object('asset_id',a.id));
   UPDATE public.private_life_player_assets SET sold_absolute_day=p_day,sold_price=v_price,sale_transaction_id=(v_tx->>'transaction_id')::uuid WHERE id=a.id;
 END LOOP;
 SELECT coalesce(sum(principal_remaining+interest_remaining),0) INTO v_debt FROM private.tennis_emergency_loans_v1 WHERE player_id=p_player AND status='active';
 SELECT balance INTO STRICT v_balance FROM public.player_career_finance_accounts WHERE player_id=p_player;
 v_paid:=least(v_balance,v_debt);
 IF v_paid>0 THEN PERFORM private.tennis_recovery_post_v1(p_player,-v_paid,'bankruptcy_debt_settlement','bankruptcy-settlement',p_day,jsonb_build_object('debt',v_debt)); END IF;
 UPDATE private.tennis_emergency_loans_v1 SET status='liquidated' WHERE player_id=p_player AND status='active';
 UPDATE private.tennis_financial_recovery_state_v1 SET residual_debt=v_debt-v_paid,updated_at=now() WHERE player_id=p_player;
 PERFORM private.tennis_recovery_notify_v1(p_player,'bankruptcy','bankruptcy',jsonb_build_object('residual_debt',v_debt-v_paid,'monthly_rent',p_monthly_rent));
 RETURN jsonb_build_object('status','bankrupt','debt_paid',v_paid,'residual_debt',v_debt-v_paid);
END $f$;
REVOKE ALL ON FUNCTION private.tennis_recovery_bankruptcy_v1(uuid,integer,bigint) FROM PUBLIC,anon,authenticated;
