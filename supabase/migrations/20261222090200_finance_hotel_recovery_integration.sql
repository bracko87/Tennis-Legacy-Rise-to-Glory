-- Integrate hotel recovery under the existing global activation flag.
DO $migration$
DECLARE d text; revised text;
BEGIN
 SELECT pg_get_functiondef('public.post_career_finance_transaction_v1(uuid,bigint,text,text,text,text,text,text,jsonb,boolean,integer)'::regprocedure) INTO d;
 IF position('private.tennis_hotel_recovery_issue_v1' in d)>0 THEN RETURN; END IF;
 revised:=replace(d,'  if p_require_funds and p_amount<0 and a.balance+p_amount<0 then', $patch$
  -- Recheck after acquiring the account lock, including concurrent retries.
  select * into t from public.career_finance_transactions where player_id=p_player_id and idempotency_key=p_idempotency_key;
  if t.id is not null then return jsonb_build_object('status','already_posted','transaction_id',t.id,'amount',t.amount,'balance',t.balance_after); end if;
  if p_amount<0 and a.balance+p_amount<0 and p_category='hotel' and p_subcategory='tournament_hotel' and p_source_type='tournament' and not p_require_funds then
    if private.tennis_hotel_recovery_issue_v1(p_player_id,abs(p_amount),p_idempotency_key,
       coalesce(p_game_absolute_day,(select public.game_day_absolute_v1(d.season,d.month,d.day) from public.get_current_game_day_internal_v1() d))) then
      select * into strict a from public.player_career_finance_accounts where player_id=p_player_id for update;
    end if;
    if a.balance+p_amount<0 then raise exception 'Mandatory hotel expense remains outstanding: %',p_idempotency_key; end if;
  end if;
  if p_require_funds and p_amount<0 and a.balance+p_amount<0 then$patch$);
 IF revised=d OR position('private.tennis_hotel_recovery_issue_v1' in revised)=0 THEN RAISE EXCEPTION 'Finance posting source mismatch'; END IF;
 EXECUTE revised;
END $migration$;
