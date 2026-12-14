do $test$
begin
 if exists(select 1 from pg_trigger where tgname in ('tennis_vote_membership_coverage_v1','tennis_vote_trial_coverage_v1','tennis_vote_invoice_trial_coverage_v1')) then raise exception 'coverage triggers survived recovery';end if;
 if not exists(select 1 from public.tennis_vote_rollout_v1 where id and not enabled) then raise exception 'rollout state changed';end if;
 if (select count(*) from auth.users)<>6 then raise exception 'fixture users lost';end if;
 if exists(select 1 from public.coin_ledger where reference_id like 'tennis-vote:v1:%') or exists(select 1 from public.tennis_vote_accounts_v1) then raise exception 'unexpected reward records';end if;
 if has_function_privilege('anon','public.has_active_premium_v1()','execute') or not has_function_privilege('authenticated','public.has_active_premium_v1()','execute') then raise exception 'existing Premium ACL changed';end if;
end $test$;
