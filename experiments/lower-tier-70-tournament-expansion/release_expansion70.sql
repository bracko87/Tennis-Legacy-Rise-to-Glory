-- Tennis Legacy Expansion 70: MANUAL RELEASE CANDIDATE. Not an automatic migration.
-- Default outcome is ROLLBACK. Do not execute on production without separate approval.
-- Prepare a verified backup and a quiet release window; change final ROLLBACK to COMMIT
-- only in the explicitly approved deployment copy. Stop on any error.
BEGIN;
SET LOCAL lock_timeout='3s';
SET LOCAL statement_timeout='60s';
SET LOCAL search_path=pg_catalog,public,control_center_private;
-- Serialize calendar writers; no clock changes or season migration execution.
SELECT pg_advisory_xact_lock(2026,70001);
LOCK TABLE public.tournament_series, public.tournament_editions,
 public.tournament_schedule_slots, public.tournament_world_competitions,
 public.tournament_prize_pools, public.tournament_prize_payouts IN SHARE ROW EXCLUSIVE MODE;
DO $release$
DECLARE v_seconds bigint;
BEGIN
 SELECT game_total_seconds INTO STRICT v_seconds FROM public.get_game_clock_v1();
 -- Stop before May 1, conservatively ahead of first July registration.
 IF v_seconds IS NULL OR v_seconds<0 OR v_seconds>=120*86400 THEN
  RAISE EXCEPTION 'Release window closed; re-review current game time';
 END IF;
 IF (SELECT count(*) FROM public.tournament_series)<>597
 OR EXISTS(SELECT 1 FROM public.tournament_series WHERE slug LIKE 'expansion70-%')
 OR (SELECT count(*) FROM public.tournament_editions WHERE season_number=1)<>597
 OR (SELECT count(*) FROM public.tournament_schedule_slots sl JOIN public.tournament_editions e ON e.id=sl.tournament_edition_id WHERE e.season_number=1)<>613
 OR (SELECT count(*) FROM public.tournament_world_competitions c JOIN public.tournament_editions e ON e.id=c.tournament_edition_id WHERE e.season_number=1)<>1194
 OR EXISTS(SELECT 1 FROM public.tournament_editions WHERE season_number>2)
 OR (SELECT count(*) FROM public.tournament_editions WHERE season_number=2) NOT IN (0,597)
 THEN RAISE EXCEPTION 'Unexpected baseline, partial Season 2 or already installed'; END IF;
END $release$;
-- Review-only compatibility patch. Fail before any replacement on production definition drift.
-- Normalize CRLF to LF only: Windows checkouts may preserve line endings inside dollar quotes,
-- while pg_get_functiondef emits LF in generated headers. All other characters remain exact.
DO $guard$
BEGIN
 IF replace(pg_get_functiondef('control_center_private.verify_tennis_season2_calendar_v1()'::regprocedure),chr(13)||chr(10),chr(10)) IS DISTINCT FROM replace($old$CREATE OR REPLACE FUNCTION control_center_private.verify_tennis_season2_calendar_v1()
 RETURNS jsonb
 LANGUAGE sql
 STABLE
 SET search_path TO 'pg_catalog', 'public', 'control_center_private'
AS $function$
with
s1e as (select id,tournament_series_id from public.tournament_editions where season_number=1),
s2e as (select id,tournament_series_id,status from public.tournament_editions where season_number=2),
counts as (
  select
    (select count(*) from s1e) source_editions,
    (select count(*) from s2e) target_editions,
    (select count(*) from public.tournament_schedule_slots sl join s1e e on e.id=sl.tournament_edition_id) source_slots,
    (select count(*) from public.tournament_schedule_slots sl join s2e e on e.id=sl.tournament_edition_id) target_slots,
    (select count(*) from public.tournament_world_competitions wc join s1e e on e.id=wc.tournament_edition_id) source_competitions,
    (select count(*) from public.tournament_world_competitions wc join s2e e on e.id=wc.tournament_edition_id) target_competitions,
    (select count(distinct sl.season_week) from public.tournament_schedule_slots sl join s2e e on e.id=sl.tournament_edition_id) target_weeks,
    (select count(distinct ts.category_code) from s2e e join public.tournament_series ts on ts.id=e.tournament_series_id) target_categories,
    (select count(*) from s2e e where e.status<>'scheduled') bad_edition_statuses,
    (select count(*) from public.tournament_world_competitions wc join s2e e on e.id=wc.tournament_edition_id where wc.status<>'scheduled') bad_competition_statuses,
    (select count(*) from public.tournament_matches m join public.tournament_world_competitions wc on wc.id=m.competition_id join s2e e on e.id=wc.tournament_edition_id) existing_singles_matches,
    (select count(*) from public.tournament_doubles_matches m join public.tournament_world_competitions wc on wc.id=m.competition_id join s2e e on e.id=wc.tournament_edition_id) existing_doubles_matches,
    (select count(*) from public.player_tournament_results r join public.tournament_world_competitions wc on wc.id=r.competition_id join s2e e on e.id=wc.tournament_edition_id) existing_results
),
source_slots as (
  select e.tournament_series_id,sl.season_week,sl.phase,sl.slot_order,sl.calendar_month,sl.month_week
    from s1e e join public.tournament_schedule_slots sl on sl.tournament_edition_id=e.id
),
target_slots as (
  select e.tournament_series_id,sl.season_week,sl.phase,sl.slot_order,sl.calendar_month,sl.month_week
    from s2e e join public.tournament_schedule_slots sl on sl.tournament_edition_id=e.id
),
slot_differences as (
  (select * from source_slots except select * from target_slots)
  union all
  (select * from target_slots except select * from source_slots)
),
source_worlds as (
  select e.tournament_series_id,wc.world from s1e e join public.tournament_world_competitions wc on wc.tournament_edition_id=e.id
),
target_worlds as (
  select e.tournament_series_id,wc.world from s2e e join public.tournament_world_competitions wc on wc.tournament_edition_id=e.id
),
world_differences as (
  (select * from source_worlds except select * from target_worlds)
  union all
  (select * from target_worlds except select * from source_worlds)
),
checks as (
 select c.*,
   (select count(*) from slot_differences) slot_mismatches,
   (select count(*) from world_differences) world_mismatches
 from counts c
),
readiness as (
 select *,
 source_editions>0
 and source_editions=target_editions
 and source_slots=target_slots
 and source_competitions=target_competitions
 and target_weeks=52
 and target_categories=10
 and bad_edition_statuses=0
 and bad_competition_statuses=0
 and existing_singles_matches=0
 and existing_doubles_matches=0
 and existing_results=0
 and slot_mismatches=0
 and world_mismatches=0 as coverage_verified
 from checks
)
select jsonb_build_object(
 'coverage_verified',coverage_verified,
 'source',jsonb_build_object('editions',source_editions,'slots',source_slots,'competitions',source_competitions),
 'target',jsonb_build_object('season',2,'editions',target_editions,'slots',target_slots,'competitions',target_competitions,'weeks',target_weeks,'categories',target_categories),
 'issues',jsonb_build_object('slot_mismatches',slot_mismatches,'world_mismatches',world_mismatches,
 'bad_edition_statuses',bad_edition_statuses,'bad_competition_statuses',bad_competition_statuses,
 'existing_singles_matches',existing_singles_matches,'existing_doubles_matches',existing_doubles_matches,
 'existing_results',existing_results),
 'note','Calendar parity against Season 1; does not certify live migration, recovery or calendar availability for a signed-in player'
) from readiness
$function$
$old$,chr(13)||chr(10),chr(10)) THEN RAISE EXCEPTION 'Function drift: verify_tennis_season2_calendar_v1'; END IF;
 IF replace(pg_get_functiondef('control_center_private.build_tennis_season2_migration_preflight_v1()'::regprocedure),chr(13)||chr(10),chr(10)) IS DISTINCT FROM replace($old$CREATE OR REPLACE FUNCTION control_center_private.build_tennis_season2_migration_preflight_v1()
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE
 SET search_path TO 'pg_catalog', 'public', 'control_center_private'
AS $function$
declare
  v_clock record;
  v_guard record;
  v_calendar jsonb;
  v_draws jsonb;
  v_closeout record;
  v_tech_due integer;
  v_tech_carry integer;
  v_main_due integer;
  v_main_carry integer;
  v_singles integer;
  v_doubles integer;
  v_runs integer;
  v_calendar_core boolean;
  v_ready_to_run boolean:=false;
begin
  select * into v_clock from public.get_game_clock_v1();
  select * into v_guard from public.season_transition_boundary_guard_v1 where id=true;
  select * into v_closeout
    from control_center_private.tennis_season1_final_closeout_v1 where season_number=1;
  v_calendar:=control_center_private.verify_tennis_season2_calendar_v1();
  v_draws:=control_center_private.verify_tennis_season2_early_preparations_v1();

  v_calendar_core:=(
    (v_calendar#>>'{source,editions}')::integer=597 and
    (v_calendar#>>'{target,editions}')::integer=597 and
    (v_calendar#>>'{source,slots}')::integer=613 and
    (v_calendar#>>'{target,slots}')::integer=613 and
    (v_calendar#>>'{source,competitions}')::integer=1194 and
    (v_calendar#>>'{target,competitions}')::integer=1194 and
    (v_calendar#>>'{target,weeks}')::integer=52 and
    (v_calendar#>>'{target,categories}')::integer=10 and
    (v_calendar#>>'{issues,slot_mismatches}')::integer=0 and
    (v_calendar#>>'{issues,world_mismatches}')::integer=0 and
    (v_calendar#>>'{issues,bad_edition_statuses}')::integer=0 and
    (v_calendar#>>'{issues,bad_competition_statuses}')::integer=0
  );

  select count(*) filter(where end_absolute_day<=366),
         count(*) filter(where end_absolute_day>366)
    into v_tech_due,v_tech_carry
  from public.player_technical_sponsor_contracts where status='active';

  select count(*) filter(where end_absolute_day<=366),
         count(*) filter(where end_absolute_day>366)
    into v_main_due,v_main_carry
  from public.player_sponsor_contracts where status='active';

  select count(*) into v_singles from public.player_ranking_contributions
    where is_active and expires_absolute_day>366;
  select count(*) into v_doubles from public.player_doubles_ranking_contributions
    where is_active and expires_absolute_day>366;
  select count(*) into v_runs from control_center_private.tennis_season_transition_runs_v1;

  return jsonb_build_object(
    'as_of',clock_timestamp(),
    'source_season',1,'target_season',2,
    'game_clock_held',coalesce(
      v_guard.enabled and v_guard.source_season=1
      and v_clock.game_total_seconds=v_guard.stop_at_total_seconds
      and v_clock.speed_multiplier=0,false),
    'season1_closeout',jsonb_build_object(
      'completed',coalesce(v_closeout.final_matches=12 and v_closeout.ranking_cycles_processed=12,false),
      'final_matches',v_closeout.final_matches,
      'published_ranking_results',v_closeout.ranking_results_published),
    'season2_calendar',jsonb_build_object(
      'core_parity_verified',coalesce(v_calendar_core,false),
      'full_eligibility_certified',false,
      'details',v_calendar),
    'early_draws',v_draws,
    'sponsorships',jsonb_build_object(
      'technical_due_at_boundary',v_tech_due,'technical_carryover',v_tech_carry,
      'main_due_at_boundary',v_main_due,'main_carryover',v_main_carry,
      'verified_for_automatic_rollover',false),
    'ranking_carryover',jsonb_build_object(
      'active_singles_contributions_past_boundary',v_singles,
      'active_doubles_contributions_past_boundary',v_doubles,
      'automatic_rollover_certified',false),
    'migration',jsonb_build_object(
      'planned_or_historical_runs',v_runs,
      'step_runner_verified',false,'backup_and_restore_verified',false,
      'two_season_dry_run_verified',false,
      'player_finance_rollover_verified',false,
      'operator_approved',false,'execution_enabled',v_ready_to_run),
    'release_blockers',jsonb_build_array(
      'Full tournament draw eligibility and integration testing',
      'Verified migration step runner and crash-safe replay',
      'Full backup and restore test',
      'Sponsorship and financial rollover certification',
      'Isolated Season 1 to 2 and Season 2 to 3 dry runs',
      'Operator approval'
    )
  );
end
$function$
$old$,chr(13)||chr(10),chr(10)) THEN RAISE EXCEPTION 'Function drift: build_tennis_season2_migration_preflight_v1'; END IF;
 IF replace(pg_get_functiondef('control_center_private.execute_tennis_season1_to2_atomic_v1(uuid)'::regprocedure),chr(13)||chr(10),chr(10)) IS DISTINCT FROM replace($old$CREATE OR REPLACE FUNCTION control_center_private.execute_tennis_season1_to2_atomic_v1(p_run_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SET search_path TO 'pg_catalog', 'public', 'control_center_private'
AS $function$
declare
 v_run record;
 v_clock public.game_clock%rowtype;
 v_game record;
 v_reg record;
 v_player record;
 v_after record;
 v_drift jsonb;
 v_tech_synced integer:=0;
 v_start timestamptz;
 v_missing integer;
 v_output jsonb;
begin
 -- The release gate is intentionally NOT certified at present and always denies
 -- execution. This routine is an implementation candidate, not production-approved.
 -- A transaction either completes every step or rolls back everything.
 perform pg_advisory_xact_lock(2026,1202);

 select * into v_run
 from control_center_private.tennis_season_transition_runs_v1
 where run_id=p_run_id for update;

 if not found or (v_run.source_season,v_run.target_season) is distinct from (1,2) then
   raise exception 'Unknown source/target season transition';
 end if;
 if v_run.status='completed' then
   raise exception 'This migration has already completed; cannot rerun';
 end if;

 perform control_center_private.assert_tennis_season1_to2_release_gate_v1(p_run_id);

 -- Approved release gate checks real evidence or one-time documented risk acceptance.
 -- Unperformed restore and two-season tests remain explicitly unverified.
 -- This lock prevents a competing invocation from cutting over simultaneously.
 select * into v_clock from public.game_clock where id=1 for update;
 if not found or v_clock.season<>1 or v_clock.is_paused=true then
   raise exception 'Source game clock is not in expected Season 1 safety-held state';
 end if;
 select * into v_game from public.get_game_clock_v1();
 if v_game.game_total_seconds<>31622399 or v_game.speed_multiplier<>0 then
   raise exception 'Season 1 boundary not held';
 end if;

 v_drift:=control_center_private.verify_tennis_season1_transition_baselines_v1(p_run_id);
 if (v_drift->>'all_unchanged')::boolean is distinct from true then
   raise exception 'Pre-transition snapshot baseline drift detected';
 end if;

 select count(*) into v_missing from control_center_private.tennis_season_transition_steps_v1
 where run_id=p_run_id;
 if v_missing<>13 then
   raise exception '13 journal steps required';
 end if;
 v_start:=clock_timestamp();

 update control_center_private.tennis_season_transition_runs_v1
 set status='running',started_at=v_start,
     preflight=coalesce(preflight,'{}'::jsonb) || jsonb_build_object('execution_preflight_snapshot',control_center_private.build_tennis_season2_migration_preflight_v1())
 where run_id=p_run_id and status='planned' and execution_enabled=true;
 if not found then
   raise exception 'Execution not enabled in the journal';
 end if;

 -- Season 1 has already closed and final ranking publication is committed.
 -- Season 2 ranking contributions are handled by the existing per-tournament
 -- defence/expiry engine; they must not reset at midnight.
 -- Player identity, skills, career balances, coin wallets and equipment remain.
 update control_center_private.tennis_season_transition_steps_v1
    set status='completed',updated_at=clock_timestamp(),
        details=details||jsonb_build_object('transaction','atomic','mode','verified_no_carryover_reset')
 where run_id=p_run_id
   and step_key in ('discover','lock','settle','snapshot','rankings',
                    'finance','development','identity','calendar');

 -- Resolve due technical sponsorships through the game's existing contract
 -- synchronizer using absolute day 366, preserving contracts crossing that day.
 -- Any failure or unintended change rolls back the entire transaction.
 for v_player in
   select distinct reg.player_id
   from control_center_private.tennis_season_transition_technical_contract_registry_v1 reg
   where reg.run_id=p_run_id
 loop
   perform public.sync_player_technical_sponsor_contracts_v1(v_player.player_id,366);
   v_tech_synced:=v_tech_synced+1;
 end loop;

 for v_reg in
  select reg.*,c.status as current_status,to_jsonb(c) as current_contract
  from control_center_private.tennis_season_transition_technical_contract_registry_v1 reg
  left join public.player_technical_sponsor_contracts c on c.id=reg.contract_id
  where reg.run_id=p_run_id
 loop
   if v_reg.handling='carryover_unchanged' and
      (v_reg.current_status is distinct from v_reg.original_status or
       v_reg.current_contract is distinct from v_reg.original_contract) then
     raise exception 'Protected crossing contract changed unexpectedly';
   end if;
   if v_reg.handling='complete_after_expiry' and v_reg.current_status<>'completed' then
     raise exception 'A due technical sponsorship was not settled';
   end if;
 end loop;

 update control_center_private.tennis_season_transition_steps_v1
   set status='completed',updated_at=clock_timestamp(),
       details=details||jsonb_build_object('contract_sync_players',v_tech_synced,
          'crossing_agreements_preserved',true)
 where run_id=p_run_id and step_key='contracts';

 -- Set the new season PAUSED at midnight (no live simulation or user action).
 -- Arm the next season's 23:59:59 guard BEFORE releasing the transaction.
 update public.game_clock set
    season=2,month=1,day=1,minute_of_day=0,
    real_anchor_at=clock_timestamp(),speed_multiplier=v_clock.speed_multiplier,
    is_paused=true,updated_at=clock_timestamp()
 where id=1 and season=1;
 if not found then
   raise exception 'Game clock season 1 cutover failed';
 end if;

 update public.season_transition_boundary_guard_v1 set
   source_season=2,stop_at_total_seconds=63244799,
   enabled=true,updated_at=clock_timestamp()
 where id=true and enabled and source_season=1
   and stop_at_total_seconds=31622399;
 if not found then
   raise exception 'Could not arm Season 2 boundary protection';
 end if;

 select * into v_after from public.get_game_clock_v1();
 if v_after.game_total_seconds<>31622400 then
    raise exception 'Post-cutover game clock did not hold Season 2 midnight';
 end if;
 if not exists(select 1 from public.game_clock where id=1 and season=2 and is_paused and speed_multiplier>0) then
    raise exception 'New game clock is not paused';
 end if;
 if (select count(*) from public.tournament_editions where season_number=2)<>597
   or (select count(*) from public.tournament_world_competitions wc
       join public.tournament_editions e on e.id=wc.tournament_edition_id
       where e.season_number=2)<>1194 then
    raise exception 'Season 2 calendar changed during cutover';
 end if;

 update control_center_private.tennis_season_transition_steps_v1
 set status='completed',updated_at=clock_timestamp(),
     details=details||jsonb_build_object('season_2_paused',true,'effective_speed',0)
 where run_id=p_run_id and step_key in ('switch','postcheck','close');

 select count(*) into v_missing
 from control_center_private.tennis_season_transition_steps_v1
 where run_id=p_run_id and status<>'completed';
 if v_missing<>0 then
    raise exception 'Not all journal steps reached completed state';
 end if;

 update control_center_private.tennis_season_transition_runs_v1
    set status='completed',finished_at=clock_timestamp()
 where run_id=p_run_id;

 v_output:=jsonb_build_object(
   'status','completed_paused','source_season',1,'target_season',2,
   'season_2_time','January 1 00:00',
   'game_clock_running',false,
   'stored_speed_multiplier',v_clock.speed_multiplier,
   'tech_sponsor_players_synced',v_tech_synced,
   'steps_completed',13,
   'requires_separate_approved_resume',true
 );
 return v_output;
end
$function$
$old$,chr(13)||chr(10),chr(10)) THEN RAISE EXCEPTION 'Function drift: execute_tennis_season1_to2_atomic_v1'; END IF;
 IF replace(pg_get_functiondef('control_center_private.build_tennis_season2_step_preparation_v1()'::regprocedure),chr(13)||chr(10),chr(10)) IS DISTINCT FROM replace($old$CREATE OR REPLACE FUNCTION control_center_private.build_tennis_season2_step_preparation_v1()
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE
 SET search_path TO 'pg_catalog', 'public', 'control_center_private'
AS $function$
declare
 v_run record;
 v_preflight jsonb;
 v_baselines jsonb;
 v_recovery jsonb;
 v_reconciled jsonb;
 v_clock record;
 v_journal_test boolean:=false;
 v_combined_test boolean:=false;
 v_day1_test boolean:=false;
 v_guards integer:=0;
 v_held boolean:=false;
 v_closeout boolean:=false;
 v_calendar boolean:=false;
 v_originals boolean:=false;
 v_next_ready boolean:=false;
begin
 select * into v_run from control_center_private.tennis_season_transition_runs_v1
 where source_season=1 and target_season=2 order by created_at desc limit 1;
 if not found then return '{}'::jsonb;end if;

 v_preflight:=control_center_private.build_tennis_season2_migration_preflight_v1();
 v_baselines:=control_center_private.verify_tennis_season1_transition_baselines_v1(v_run.run_id);
 v_recovery:=control_center_private.audit_tennis_season2_week1_extended_recovery_v1();
 v_reconciled:=control_center_private.verify_tennis_season2_week1_reconciled_draws_v1();

 select * into v_clock from public.get_game_clock_v1();
 v_held:=coalesce(v_clock.game_total_seconds=31622399 and v_clock.speed_multiplier=0,false);
 v_closeout:=coalesce((v_preflight#>>'{season1_closeout,completed}')::boolean,false);
 v_calendar:=coalesce((v_preflight#>>'{season2_calendar,core_parity_verified}')::boolean,false);
 v_originals:=coalesce((v_recovery->>'all_original_sources_match')::boolean,false);
 v_next_ready:=coalesce((v_reconciled->>'ready_for_cutover')::boolean,false);

 select exists(select 1 from control_center_private.tennis_season_atomic_rehearsal_evidence_v1
   where run_id=v_run.run_id and scenario='positive_cutover_full_rollback'
     and status='passed' and rollback_confirmed)
 into v_journal_test;
 select exists(select 1 from control_center_private.tennis_season_atomic_rehearsal_evidence_v1
   where run_id=v_run.run_id and scenario='week1_recovery_and_cutover_combined_rollback'
     and status='passed' and rollback_confirmed)
 into v_combined_test;
 select exists(select 1 from control_center_private.tennis_season2_day1_finance_career_rehearsal_v1
   where run_id=v_run.run_id and scenario='day1_career_finance_staff_idempotency'
     and status='passed' and rolled_back)
 into v_day1_test;

 select count(*) into v_guards from cron.job
 where jobid=any(array[1,3,4,6,7,9,10,11,12,13,14,15,16,17,20,21,39,44,52,53,55,61,65])
   and command like '%get_game_clock_v1()%' and command like '%is_paused%';

 return jsonb_build_object(
 'discover',jsonb_build_object('label',case when v_closeout and v_calendar and v_held then 'Verified' else 'Needs review' end,
   'detail','Year-end clock, Season 1 closeout and Season 2 calendar checked'),
 'lock',jsonb_build_object('label',case when v_journal_test and v_guards=23 then 'Rehearsed' else 'Needs testing' end,
   'detail','Transactional lock and guarded processing tested; live lock not acquired'),
 'settle',jsonb_build_object('label',case when v_closeout then 'Closeout verified' else 'Not verified' end,
   'detail','Season 1 tournament and ranking closeout checked'),
 'snapshot',jsonb_build_object('label',case when v_run.backup_verified and v_run.restore_test_verified then 'Verified' else 'Backup/restore missing' end,
   'detail','Only an independently restorable backup and restore exercise satisfy this checkpoint'),
 'rankings',jsonb_build_object('label',
   case when coalesce((v_preflight#>>'{ranking_carryover,active_singles_contributions_past_boundary}')::integer,0)>0
    and coalesce((v_preflight#>>'{ranking_carryover,active_doubles_contributions_past_boundary}')::integer,0)>0
      then 'Continuity checked' else 'Needs testing' end,
   'detail','Active ATP/WTA ranking contributions checked; live rollover not run'),
 'contracts',jsonb_build_object('label',case when v_run.contracts_verified then 'Rollback test passed' else 'Needs testing' end,
   'detail','Sponsorship expiry and preserved contract terms tested without live changes'),
 'finance',jsonb_build_object('label',case when v_run.finance_verified and v_day1_test then 'Rollback test passed' else 'Needs testing' end,
   'detail','Day 1 finance, staff salary and idempotency verified in rollback test'),
 'development',jsonb_build_object('label',case when v_day1_test then 'Partially tested' else 'Not certified' end,
   'detail','Career-day processing tested; complete training, recovery and travel rollover not certified'),
 'identity',jsonb_build_object('label',
   case when coalesce((v_baselines->>'all_unchanged')::boolean,false) then 'Baseline checked' else 'Needs review' end,
   'detail','Player population and preserved assets need final post-migration checks'),
 'calendar',jsonb_build_object('label',
   case when v_next_ready then 'Reconciled' when v_calendar and v_originals then 'Calendar prepared' else 'Needs review' end,
   'detail',case when v_next_ready then 'Week 1 real human entries reconciled' else
    '597 editions, 613 slots and 1194 competitions ready; Week 1 real player choices pending' end),
 'switch',jsonb_build_object('label',case when v_journal_test then 'Rollback test passed' else 'Not verified' end,
   'detail','Season 2 paused cutover tested; production switch not performed'),
 'postcheck',jsonb_build_object('label',case when v_combined_test then 'Rehearsed' else 'Not certified' end,
   'detail','Post-cutover comparisons rehearsed; live postchecks await actual transition'),
 'close',jsonb_build_object('label',case when v_run.status='completed' then 'Completed' else 'Awaiting execution' end,
   'detail','Final migration report is written only after a successful live transition')
 );
end
$function$
$old$,chr(13)||chr(10),chr(10)) THEN RAISE EXCEPTION 'Function drift: build_tennis_season2_step_preparation_v1'; END IF;
 IF replace(pg_get_functiondef('control_center_private.tick_tennis_two_day_season_transition_v1()'::regprocedure),chr(13)||chr(10),chr(10)) IS DISTINCT FROM replace($old$CREATE OR REPLACE FUNCTION control_center_private.tick_tennis_two_day_season_transition_v1()
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public', 'control_center_private'
AS $function$
DECLARE
  v_control control_center_private.tennis_season_maintenance_control_v1%rowtype;
  v_clock public.game_clock%rowtype;
  v_guard public.season_transition_boundary_guard_v1%rowtype;
  v_time bigint;
  v_run record;
BEGIN
  PERFORM pg_advisory_xact_lock(hashtextextended('tennis:two-day-season-transition',0));
  SELECT * INTO v_control FROM control_center_private.tennis_season_maintenance_control_v1 WHERE id=true FOR UPDATE;
  SELECT * INTO v_clock FROM public.game_clock WHERE id=1 FOR UPDATE;
  SELECT * INTO v_guard FROM public.season_transition_boundary_guard_v1 WHERE id=true;

  -- Activation is tied to the *next* real year-end guard, not a date in the
  -- current Season 2. The active game can never be accidentally re-migrated.
  IF v_control.status IN('off','announced') AND v_guard.enabled
     AND v_guard.source_season=v_clock.season THEN
    SELECT game_total_seconds INTO v_time FROM public.get_game_clock_v1();
    IF v_time>=v_guard.stop_at_total_seconds THEN
      UPDATE control_center_private.tennis_season_maintenance_control_v1
      SET status='active',source_season=v_clock.season,target_season=v_clock.season+1,
          starts_at=now(),planned_reopen_at=now()+interval '24 hours',
          revised_reopen_at=null,preseason_starts_at=null,preseason_ends_at=null,
          resumed_at=null,notice='We are migrating to the next season. Sign-in will reopen after the protected migration and verification window.',
          updated_at=now()
      WHERE id=true;
      RETURN jsonb_build_object('phase','migration_locked','source',v_clock.season,
        'expected_reopen_at',now()+interval '24 hours');
    END IF;
  END IF;

  -- Never move to preparation merely because the 24h timer expired.
  -- The operator's actual, approved runner MUST have completed the transition
  -- and the final postcheck, using the exact source/target pair from this run.
  IF v_control.status IN('active','extended')
     AND now()>=v_control.planned_reopen_at THEN
    SELECT r.run_id,r.status,r.finished_at,r.operator_approved,r.finance_verified,
           r.contracts_verified,r.execution_enabled
    INTO v_run
    FROM control_center_private.tennis_season_transition_runs_v1 r
    WHERE r.source_season=v_control.source_season
      AND r.target_season=v_control.target_season
      AND r.finished_at>=v_control.starts_at
      AND r.status='completed'
    ORDER BY r.finished_at DESC LIMIT 1;

    IF v_run.status='completed'
      AND v_run.finished_at>=v_control.starts_at
      AND v_run.operator_approved AND v_run.execution_enabled
      AND v_run.finance_verified AND v_run.contracts_verified
      AND v_clock.season=v_control.target_season
      AND EXISTS(
        SELECT 1 FROM control_center_private.tennis_season_transition_steps_v1 s
        WHERE s.run_id=v_run.run_id AND s.step_key='postcheck' AND s.status='completed'
      )
    THEN
      -- Migrate/verify first, then grant 24 full real hours at Jan 1 00:00.
      UPDATE public.game_clock
      SET season=v_control.target_season,month=1,day=1,minute_of_day=0,
          is_paused=true,speed_multiplier=2,real_anchor_at=now(),updated_at=now()
      WHERE id=1;

      UPDATE public.season_transition_boundary_guard_v1
      SET source_season=v_control.target_season,
          stop_at_total_seconds=v_control.target_season::bigint*31622400-1,
          enabled=true,updated_at=now()
      WHERE id=true;

      UPDATE control_center_private.tennis_season_maintenance_control_v1
      SET status='preseason',preseason_starts_at=now(),
          preseason_ends_at=now()+interval '24 hours',
          notice='Welcome to the new season! The clock is paused for 24 real hours so you can prepare and apply for January tournaments.',
          updated_at=now()
      WHERE id=true;

      RETURN jsonb_build_object('phase','preseason','target',v_control.target_season,
        'clock_resumes_at',now()+interval '24 hours');
    END IF;
    RETURN jsonb_build_object('phase','migration_delayed',
      'expected_reopen_at',v_control.planned_reopen_at,
      'reason','waiting_for_verified_completion_and_postcheck');
  END IF;

  IF v_control.status='preseason' AND now()>=v_control.preseason_ends_at THEN
    IF v_clock.season<>v_control.target_season THEN
      RAISE EXCEPTION 'Cannot resume: active game-clock season % is not expected season %',
        v_clock.season,v_control.target_season;
    END IF;
    UPDATE public.game_clock SET is_paused=false,speed_multiplier=2,
      real_anchor_at=now(),updated_at=now() WHERE id=1;
    UPDATE control_center_private.tennis_season_maintenance_control_v1
    SET status='off',resumed_at=now(),notice=null,updated_at=now() WHERE id=true;
    RETURN jsonb_build_object('phase','playing','speed',2,'season',v_control.target_season);
  END IF;
  RETURN jsonb_build_object('phase',v_control.status);
END
$function$
$old$,chr(13)||chr(10),chr(10)) THEN RAISE EXCEPTION 'Function drift: tick_tennis_two_day_season_transition_v1'; END IF;
END
$guard$;
-- Season 2 baseline is currently absent in production. Prepare only calendar structure
-- using Season 1 identities, never copy statuses, results, applications or matches.
-- If already completely prepared, preserve it and verify exact parity instead.
DO $baseline$
BEGIN
 IF NOT EXISTS(SELECT 1 FROM public.tournament_editions WHERE season_number=2) THEN
  INSERT INTO public.tournament_editions(tournament_series_id,season_number,status)
  SELECT tournament_series_id,2,'scheduled' FROM public.tournament_editions WHERE season_number=1;
  INSERT INTO public.tournament_schedule_slots(tournament_edition_id,calendar_month,month_week,season_week,phase,slot_order)
  SELECT target.id,sl.calendar_month,sl.month_week,sl.season_week,sl.phase,sl.slot_order
  FROM public.tournament_schedule_slots sl JOIN public.tournament_editions source ON source.id=sl.tournament_edition_id
  JOIN public.tournament_editions target ON target.tournament_series_id=source.tournament_series_id AND target.season_number=2
  WHERE source.season_number=1;
  INSERT INTO public.tournament_world_competitions(tournament_edition_id,world,status)
  SELECT target.id,c.world,'scheduled' FROM public.tournament_world_competitions c
  JOIN public.tournament_editions source ON source.id=c.tournament_edition_id
  JOIN public.tournament_editions target ON target.tournament_series_id=source.tournament_series_id AND target.season_number=2
  WHERE source.season_number=1;
 END IF;
 IF (control_center_private.verify_tennis_season2_calendar_v1()->>'coverage_verified')::boolean IS DISTINCT FROM true
 THEN RAISE EXCEPTION 'Legacy Season 2 parity failed'; END IF;
END $baseline$;
-- Release candidate; transaction and approval gates are provided by the wrapper.
CREATE SCHEMA IF NOT EXISTS control_center_private;
CREATE TABLE control_center_private.tennis_expansion70_manifest_v1 (
 slug text PRIMARY KEY, city text NOT NULL UNIQUE, country_code text NOT NULL,
 category_code text NOT NULL CHECK(category_code IN ('futures_15','futures_25','challenger_50')),
 surface text NOT NULL CHECK(surface IN ('clay','hard','grass')),
 environment text NOT NULL CHECK(environment IN ('indoor','outdoor')),
 latitude double precision NOT NULL CHECK(latitude BETWEEN -90 AND 90),
 longitude double precision NOT NULL CHECK(longitude BETWEEN -180 AND 180),
 first_season int NOT NULL CHECK(first_season IN (1,2)),
 calendar_month int NOT NULL, month_week int NOT NULL, season_week int NOT NULL,
 CHECK((first_season=1 AND calendar_month BETWEEN 7 AND 12 AND season_week BETWEEN 27 AND 51)
 OR (first_season=2 AND calendar_month BETWEEN 1 AND 6 AND season_week BETWEEN 4 AND 26))
);
REVOKE ALL ON control_center_private.tennis_expansion70_manifest_v1 FROM PUBLIC;
INSERT INTO control_center_private.tennis_expansion70_manifest_v1 VALUES
('expansion70-01','Trondheim','NO','futures_15','clay','outdoor',63.43,10.4,1,7,1,27),
('expansion70-02','Oulu','FI','futures_15','hard','outdoor',65.01,25.47,1,7,2,28),
('expansion70-03','Saskatoon','CA','challenger_50','hard','outdoor',52.13,-106.67,1,7,3,29),
('expansion70-04','Innsbruck','AT','challenger_50','clay','outdoor',47.27,11.39,1,7,4,30),
('expansion70-05','Galway','IE','futures_15','hard','outdoor',53.27,-9.05,1,7,1,27),
('expansion70-06','Tartu','EE','futures_25','clay','outdoor',58.38,26.72,1,7,2,28),
('expansion70-07','Gdańsk','PL','challenger_50','clay','outdoor',54.35,18.65,1,8,1,31),
('expansion70-08','Maribor','SI','futures_25','clay','outdoor',46.55,15.65,1,8,2,32),
('expansion70-09','Banská Bystrica','SK','futures_15','hard','indoor',48.74,19.15,1,8,3,33),
('expansion70-10','Kelowna','CA','futures_15','hard','outdoor',49.89,-119.5,1,8,4,34),
('expansion70-11','Burlington','US','futures_15','hard','outdoor',44.48,-73.21,1,8,5,35),
('expansion70-12','Hakodate','JP','challenger_50','hard','outdoor',41.77,140.73,1,8,1,31),
('expansion70-13','Novi Sad','RS','challenger_50','clay','outdoor',45.27,19.83,1,9,1,36),
('expansion70-14','Mostar','BA','futures_25','clay','outdoor',43.34,17.81,1,9,2,37),
('expansion70-15','Sibiu','RO','futures_25','clay','outdoor',45.79,24.15,1,9,3,38),
('expansion70-16','Burgas','BG','futures_15','clay','outdoor',42.5,27.47,1,9,4,39),
('expansion70-17','Bishoftu','ET','futures_15','clay','outdoor',8.75,38.98,1,11,3,46),
('expansion70-18','Dalian','CN','challenger_50','hard','outdoor',38.91,121.61,1,9,2,37),
('expansion70-19','Paphos','CY','futures_15','hard','outdoor',34.78,32.42,1,10,1,40),
('expansion70-20','Kalamata','GR','futures_25','clay','outdoor',37.04,22.11,1,10,2,41),
('expansion70-21','Tirana','AL','challenger_50','clay','outdoor',41.33,19.82,1,10,3,42),
('expansion70-22','Samarkand','UZ','futures_25','hard','outdoor',39.65,66.96,1,10,4,43),
('expansion70-23','Daecheon','KR','futures_15','hard','outdoor',36.35,126.59,1,10,1,40),
('expansion70-24','Pécs','HU','futures_15','hard','indoor',46.07,18.23,1,10,2,41),
('expansion70-25','Salalah','OM','futures_15','hard','outdoor',17.02,54.09,1,11,1,44),
('expansion70-26','Luxor','EG','futures_25','hard','outdoor',25.69,32.64,1,11,2,45),
('expansion70-27','Swakopmund','NA','futures_25','hard','outdoor',-22.68,14.53,1,11,3,46),
('expansion70-28','Tandil','AR','challenger_50','clay','outdoor',-37.32,-59.13,1,11,4,47),
('expansion70-29','Pelotas','BR','futures_15','clay','outdoor',-31.77,-52.34,1,11,5,48),
('expansion70-30','Tromsø','NO','futures_15','hard','indoor',69.65,18.96,1,11,1,44),
('expansion70-31','Whakatāne','NZ','futures_15','hard','outdoor',-37.96,176.99,1,12,1,49),
('expansion70-32','Albany','AU','challenger_50','hard','outdoor',-35.02,117.88,1,12,2,50),
('expansion70-33','Matola','MZ','futures_25','hard','outdoor',-25.96,32.46,1,7,3,29),
('expansion70-34','La Serena','CL','challenger_50','clay','outdoor',-29.9,-71.25,1,12,2,50),
('expansion70-35','San Rafael','AR','futures_25','clay','outdoor',-34.62,-68.33,1,12,1,49),
('expansion70-36','Rocha','UY','futures_15','clay','outdoor',-34.48,-54.33,2,1,4,4),
('expansion70-37','Lisburn','GB','futures_15','hard','indoor',54.51,-6.04,2,2,3,7),
('expansion70-38','Timaru','NZ','challenger_50','hard','outdoor',-44.4,171.25,2,1,4,4),
('expansion70-39','Esperance','AU','futures_15','hard','outdoor',-33.86,121.89,2,1,4,4),
('expansion70-40','Muscat','OM','challenger_50','hard','outdoor',23.59,58.41,2,2,1,5),
('expansion70-41','San Fernando','TT','futures_25','hard','outdoor',10.28,-61.46,2,2,2,6),
('expansion70-42','Oaxaca','MX','challenger_50','hard','outdoor',17.07,-96.73,2,2,1,5),
('expansion70-43','Ponce','PR','futures_25','hard','outdoor',18.01,-66.61,2,2,2,6),
('expansion70-44','Mindelo','CV','futures_15','hard','outdoor',16.89,-24.99,2,2,3,7),
('expansion70-45','Saint-Pierre','RE','futures_15','hard','outdoor',-21.34,55.48,2,6,2,23),
('expansion70-46','Kandy','LK','futures_15','clay','outdoor',7.29,80.64,2,2,1,5),
('expansion70-47','Hua Hin','TH','challenger_50','hard','outdoor',12.57,99.96,2,2,2,6),
('expansion70-48','Larnaca','CY','futures_25','hard','outdoor',34.92,33.63,2,3,1,9),
('expansion70-49','Almería','ES','challenger_50','clay','outdoor',36.84,-2.46,2,3,2,10),
('expansion70-50','Tétouan','MA','futures_25','clay','outdoor',35.57,-5.37,2,3,3,11),
('expansion70-51','Biskra','DZ','futures_15','clay','outdoor',34.85,5.73,2,3,4,12),
('expansion70-52','Pokhara','NP','futures_15','hard','outdoor',28.21,83.99,2,3,5,13),
('expansion70-53','Rajkot','IN','futures_15','hard','outdoor',22.3,70.8,2,2,4,8),
('expansion70-54','Faro','PT','challenger_50','hard','outdoor',37.02,-7.93,2,4,1,14),
('expansion70-55','Jerez','ES','futures_25','clay','outdoor',36.69,-6.14,2,4,2,15),
('expansion70-56','Patras','GR','futures_25','clay','outdoor',38.25,21.73,2,4,3,16),
('expansion70-57','Sfax','TN','futures_15','clay','outdoor',34.74,10.76,2,4,4,17),
('expansion70-58','Okayama','JP','challenger_50','hard','outdoor',34.66,133.93,2,4,1,14),
('expansion70-59','Tainan','TW','futures_15','hard','outdoor',22.99,120.21,2,4,2,15),
('expansion70-60','Trebinje','BA','futures_15','clay','outdoor',42.71,18.34,2,5,1,18),
('expansion70-61','Ohrid','MK','challenger_50','clay','outdoor',41.12,20.8,2,5,2,19),
('expansion70-62','Niš','RS','futures_25','clay','outdoor',43.32,21.9,2,5,3,20),
('expansion70-63','Olomouc','CZ','futures_25','clay','outdoor',49.59,17.25,2,5,4,21),
('expansion70-64','Passau','DE','futures_15','clay','outdoor',48.57,13.46,2,5,1,18),
('expansion70-65','Lethbridge','CA','futures_15','hard','outdoor',49.69,-112.84,2,5,2,19),
('expansion70-66','Limerick','IE','futures_15','hard','outdoor',52.66,-8.63,2,6,1,22),
('expansion70-67','Stavanger','NO','challenger_50','hard','outdoor',58.97,5.73,2,6,2,23),
('expansion70-68','Luleå','SE','futures_25','clay','outdoor',65.58,22.15,2,6,3,24),
('expansion70-69','Ventspils','LV','futures_25','clay','outdoor',57.39,21.56,2,6,4,25),
('expansion70-70','Lübeck','DE','challenger_50','clay','outdoor',53.87,10.69,2,6,5,26);

-- Compare to the approved manifest, never to the target calendar itself.
CREATE FUNCTION control_center_private.tennis_expansion70_calendar_ok_v1(p_season integer)
RETURNS boolean LANGUAGE sql STABLE SET search_path TO pg_catalog, public, control_center_private AS $f$
WITH wanted AS (
 SELECT m.*,s.id AS series_id FROM control_center_private.tennis_expansion70_manifest_v1 m
 LEFT JOIN public.tournament_series s ON s.slug=m.slug
 WHERE m.first_season<=p_season
), actual AS (
 SELECT e.id,e.tournament_series_id,s.slug FROM public.tournament_editions e
 JOIN public.tournament_series s ON s.id=e.tournament_series_id
 WHERE e.season_number=p_season AND s.slug LIKE 'expansion70-%'
), expected_slots AS (
 SELECT slug,calendar_month,month_week,season_week,'full'::text phase,1 slot_order FROM wanted
), actual_slots AS (
 SELECT a.slug,sl.calendar_month::int,sl.month_week::int,sl.season_week::int,sl.phase,sl.slot_order::int
 FROM actual a JOIN public.tournament_schedule_slots sl ON sl.tournament_edition_id=a.id
), expected_worlds AS (
 SELECT slug,w.world FROM wanted CROSS JOIN (VALUES('ATP'),('WTA')) w(world)
), actual_worlds AS (
 SELECT a.slug,c.world FROM actual a JOIN public.tournament_world_competitions c ON c.tournament_edition_id=a.id
)
SELECT p_season>=1
 AND (SELECT count(*) FROM wanted)=CASE WHEN p_season=1 THEN 35 ELSE 70 END
 AND NOT EXISTS (
   SELECT 1 FROM wanted m LEFT JOIN public.tournament_series s ON s.id=m.series_id
   WHERE s.id IS NULL OR (s.city,s.country_code,s.category_code,s.surface,s.environment,s.latitude,s.longitude)
      IS DISTINCT FROM (m.city,m.country_code,m.category_code,m.surface,m.environment,m.latitude,m.longitude)
 )
 AND NOT EXISTS ((SELECT slug FROM wanted EXCEPT ALL SELECT slug FROM actual)
    UNION ALL (SELECT slug FROM actual EXCEPT ALL SELECT slug FROM wanted))
 AND NOT EXISTS ((SELECT * FROM expected_slots EXCEPT ALL SELECT * FROM actual_slots)
    UNION ALL (SELECT * FROM actual_slots EXCEPT ALL SELECT * FROM expected_slots))
 AND NOT EXISTS ((SELECT * FROM expected_worlds EXCEPT ALL SELECT * FROM actual_worlds)
    UNION ALL (SELECT * FROM actual_worlds EXCEPT ALL SELECT * FROM expected_worlds))
$f$;
REVOKE ALL ON FUNCTION control_center_private.tennis_expansion70_calendar_ok_v1(integer) FROM PUBLIC;

-- Use the same transaction/advisory lock for initial creation and each annual preparation.
-- Never repair/overwrite an already existing edition: drift or partial rows fail closed.
CREATE FUNCTION control_center_private.prepare_tennis_expansion70_calendar_v1(p_season integer)
RETURNS integer LANGUAGE plpgsql SET search_path TO pg_catalog, public, control_center_private AS $f$
DECLARE v_added integer;
BEGIN
 IF p_season IS NULL OR p_season<1 THEN RAISE EXCEPTION 'Invalid expansion season'; END IF;
 PERFORM pg_advisory_xact_lock(2026,70001);
 IF (SELECT count(*) FROM control_center_private.tennis_expansion70_manifest_v1)<>70 THEN
    RAISE EXCEPTION 'Invalid expansion manifest'; END IF;
 WITH new_editions AS (
   INSERT INTO public.tournament_editions(tournament_series_id,season_number,status)
   SELECT s.id,p_season,'scheduled' FROM control_center_private.tennis_expansion70_manifest_v1 m
   JOIN public.tournament_series s ON s.slug=m.slug WHERE m.first_season<=p_season
   ON CONFLICT (tournament_series_id,season_number) DO NOTHING
   RETURNING id,tournament_series_id
 ), slots AS (
   INSERT INTO public.tournament_schedule_slots(tournament_edition_id,calendar_month,month_week,season_week,phase,slot_order)
   SELECT e.id,m.calendar_month,m.month_week,m.season_week,'full',1
   FROM new_editions e JOIN public.tournament_series s ON s.id=e.tournament_series_id
   JOIN control_center_private.tennis_expansion70_manifest_v1 m ON m.slug=s.slug RETURNING id
 ), comps AS (
   INSERT INTO public.tournament_world_competitions(tournament_edition_id,world,status)
   SELECT e.id,w.world,'scheduled' FROM new_editions e CROSS JOIN (VALUES('ATP'),('WTA')) w(world) RETURNING id
 )
 SELECT count(*) INTO v_added FROM new_editions;
 IF NOT control_center_private.tennis_expansion70_calendar_ok_v1(p_season) THEN
   RAISE EXCEPTION 'Expansion calendar mismatch for season %',p_season;
 END IF;
 RETURN v_added;
END
$f$;
REVOKE ALL ON FUNCTION control_center_private.prepare_tennis_expansion70_calendar_v1(integer) FROM PUBLIC;

-- Initial insert only. Approved bundled artwork is keyed by stable expansion slug.
-- Reject existing city names, including accent/space variations, and never overwrite any series.
DO $f$
BEGIN
 PERFORM pg_advisory_xact_lock(2026,70001);
 IF EXISTS (SELECT 1 FROM control_center_private.tennis_expansion70_manifest_v1 m
 JOIN public.tournament_series s ON s.slug=m.slug OR
 lower(regexp_replace(translate(s.city,'áàâäãåčćçéèêëíìîïłñńóòôöõřśšúùûüýžźżÁÀÂÄÃÅČĆÇÉÈÊËÍÌÎÏŁÑŃÓÒÔÖÕŘŚŠÚÙÛÜÝŽŹŻ','aaaaaaccceeeeiiiilnnooooorssuuuuyzzzAAAAAACCCEEEEIIIILNNOOOOORSSUUUUYZZZ'),'[^[:alnum:]]','','g'))
 =lower(regexp_replace(translate(m.city,'áàâäãåčćçéèêëíìîïłñńóòôöõřśšúùûüýžźżÁÀÂÄÃÅČĆÇÉÈÊËÍÌÎÏŁÑŃÓÒÔÖÕŘŚŠÚÙÛÜÝŽŹŻ','aaaaaaccceeeeiiiilnnooooorssuuuuyzzzAAAAAACCCEEEEIIIILNNOOOOORSSUUUUYZZZ'),'[^[:alnum:]]','','g')))
 THEN RAISE EXCEPTION 'Existing city or expansion slug'; END IF;
 IF EXISTS(SELECT 1 FROM control_center_private.tennis_expansion70_manifest_v1 m WHERE NOT EXISTS(
 SELECT 1 FROM public.tournament_schedule_slots s WHERE (s.calendar_month,s.month_week,s.season_week)=(m.calendar_month,m.month_week,m.season_week)))
 THEN RAISE EXCEPTION 'Calendar slot is not in the existing game schedule'; END IF;
END
$f$;
CREATE TEMP TABLE expansion70_install_map ON COMMIT DROP AS
SELECT m.*,gen_random_uuid() AS series_id,t.id AS template_id
FROM control_center_private.tennis_expansion70_manifest_v1 m CROSS JOIN LATERAL (
 SELECT s.id FROM public.tournament_series s JOIN public.tournament_prize_pools p ON p.tournament_series_id=s.id
 WHERE s.category_code=m.category_code AND
 (SELECT count(*) FROM public.tournament_prize_payouts pp WHERE pp.tournament_series_id=s.id)=8
 ORDER BY abs(p.announced_pool_usd-CASE m.category_code WHEN 'futures_15' THEN 20000 WHEN 'futures_25' THEN 33000 ELSE 65000 END),s.id LIMIT 1
) t;
DO $f$ BEGIN IF (SELECT count(*) FROM expansion70_install_map)<>70 THEN RAISE EXCEPTION 'Missing prize templates'; END IF; END $f$;
INSERT INTO public.tournament_series(id,slug,name,city,country_code,category_code,surface,environment,latitude,longitude,is_active,logo_url)
SELECT series_id,slug,city||CASE WHEN category_code='challenger_50' THEN ' Challenger' ELSE ' Futures' END,city,country_code,category_code,surface,environment,latitude,longitude,false,'/tournament-logos/expansion70/'||slug||'.webp' FROM expansion70_install_map;
INSERT INTO public.tournament_prize_pools(tournament_series_id,announced_pool_usd,distributed_pool_usd)
SELECT m.series_id,p.announced_pool_usd,0 FROM expansion70_install_map m JOIN public.tournament_prize_pools p ON p.tournament_series_id=m.template_id;
INSERT INTO public.tournament_prize_payouts(tournament_series_id,stage_code,stage_label,draw_type,finisher_count,payout_per_player_usd,sort_order)
SELECT m.series_id,p.stage_code,p.stage_label,p.draw_type,p.finisher_count,p.payout_per_player_usd,p.sort_order FROM expansion70_install_map m JOIN public.tournament_prize_payouts p ON p.tournament_series_id=m.template_id;
SELECT control_center_private.prepare_tennis_expansion70_calendar_v1(1) AS season1_added;
SELECT control_center_private.prepare_tennis_expansion70_calendar_v1(2) AS season2_added;
-- Keep inactive for private review. Activation requires a separate approved release.


CREATE OR REPLACE FUNCTION control_center_private.verify_tennis_season2_calendar_v1()
 RETURNS jsonb
 LANGUAGE sql
 STABLE
 SET search_path TO 'pg_catalog', 'public', 'control_center_private'
AS $function$
with
s1e as (select id,tournament_series_id from public.tournament_editions where season_number=1),
s2e as (select id,tournament_series_id,status from public.tournament_editions where season_number=2),
counts as (
  select
    (select count(*) from s1e) source_editions,
    (select count(*) from s2e) target_editions,
    (select count(*) from public.tournament_schedule_slots sl join s1e e on e.id=sl.tournament_edition_id) source_slots,
    (select count(*) from public.tournament_schedule_slots sl join s2e e on e.id=sl.tournament_edition_id) target_slots,
    (select count(*) from public.tournament_world_competitions wc join s1e e on e.id=wc.tournament_edition_id) source_competitions,
    (select count(*) from public.tournament_world_competitions wc join s2e e on e.id=wc.tournament_edition_id) target_competitions,
    (select count(distinct sl.season_week) from public.tournament_schedule_slots sl join s2e e on e.id=sl.tournament_edition_id) target_weeks,
    (select count(distinct ts.category_code) from s2e e join public.tournament_series ts on ts.id=e.tournament_series_id) target_categories,
    (select count(*) from s2e e where e.status<>'scheduled') bad_edition_statuses,
    (select count(*) from public.tournament_world_competitions wc join s2e e on e.id=wc.tournament_edition_id where wc.status<>'scheduled') bad_competition_statuses,
    (select count(*) from public.tournament_matches m join public.tournament_world_competitions wc on wc.id=m.competition_id join s2e e on e.id=wc.tournament_edition_id) existing_singles_matches,
    (select count(*) from public.tournament_doubles_matches m join public.tournament_world_competitions wc on wc.id=m.competition_id join s2e e on e.id=wc.tournament_edition_id) existing_doubles_matches,
    (select count(*) from public.player_tournament_results r join public.tournament_world_competitions wc on wc.id=r.competition_id join s2e e on e.id=wc.tournament_edition_id) existing_results
),
source_slots as (
  select e.tournament_series_id,sl.season_week,sl.phase,sl.slot_order,sl.calendar_month,sl.month_week
    from s1e e join public.tournament_schedule_slots sl on sl.tournament_edition_id=e.id
  union all
  select ts.id,m.season_week::smallint,'full'::text,1::smallint,m.calendar_month::smallint,m.month_week::smallint
  from control_center_private.tennis_expansion70_manifest_v1 m
  join public.tournament_series ts on ts.slug=m.slug where m.first_season=2
),
target_slots as (
  select e.tournament_series_id,sl.season_week,sl.phase,sl.slot_order,sl.calendar_month,sl.month_week
    from s2e e join public.tournament_schedule_slots sl on sl.tournament_edition_id=e.id
),
slot_differences as (
  (select * from source_slots except all select * from target_slots)
  union all
  (select * from target_slots except all select * from source_slots)
),
source_worlds as (
  select e.tournament_series_id,wc.world from s1e e join public.tournament_world_competitions wc on wc.tournament_edition_id=e.id
  union all
  select ts.id,w.world from control_center_private.tennis_expansion70_manifest_v1 m
  join public.tournament_series ts on ts.slug=m.slug
  cross join (values('ATP'),('WTA')) w(world) where m.first_season=2
),
target_worlds as (
  select e.tournament_series_id,wc.world from s2e e join public.tournament_world_competitions wc on wc.tournament_edition_id=e.id
),
world_differences as (
  (select * from source_worlds except all select * from target_worlds)
  union all
  (select * from target_worlds except all select * from source_worlds)
),
checks as (
 select c.*,
   (select count(*) from slot_differences) slot_mismatches,
   (select count(*) from world_differences) world_mismatches
 from counts c
),
readiness as (
 select *,
 source_editions=632 and target_editions=667
 and source_slots=648 and target_slots=683
 and source_competitions=1264 and target_competitions=1334
 and control_center_private.tennis_expansion70_calendar_ok_v1(1)
 and control_center_private.tennis_expansion70_calendar_ok_v1(2)
 and target_weeks=52
 and target_categories=10
 and bad_edition_statuses=0
 and bad_competition_statuses=0
 and existing_singles_matches=0
 and existing_doubles_matches=0
 and existing_results=0
 and slot_mismatches=0
 and world_mismatches=0 as coverage_verified
 from checks
)
select jsonb_build_object(
 'coverage_verified',coverage_verified,
 'source',jsonb_build_object('editions',source_editions,'slots',source_slots,'competitions',source_competitions),
 'target',jsonb_build_object('season',2,'editions',target_editions,'slots',target_slots,'competitions',target_competitions,'weeks',target_weeks,'categories',target_categories),
 'issues',jsonb_build_object('slot_mismatches',slot_mismatches,'world_mismatches',world_mismatches,
 'bad_edition_statuses',bad_edition_statuses,'bad_competition_statuses',bad_competition_statuses,
 'existing_singles_matches',existing_singles_matches,'existing_doubles_matches',existing_doubles_matches,
 'existing_results',existing_results),
 'note','Calendar parity against Season 1 plus 35 independently declared first-half expansion events; does not certify live migration, recovery or calendar availability for a signed-in player'
) from readiness
$function$;

CREATE OR REPLACE FUNCTION control_center_private.build_tennis_season2_migration_preflight_v1()
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE
 SET search_path TO 'pg_catalog', 'public', 'control_center_private'
AS $function$
declare
  v_clock record;
  v_guard record;
  v_calendar jsonb;
  v_draws jsonb;
  v_closeout record;
  v_tech_due integer;
  v_tech_carry integer;
  v_main_due integer;
  v_main_carry integer;
  v_singles integer;
  v_doubles integer;
  v_runs integer;
  v_calendar_core boolean;
  v_ready_to_run boolean:=false;
begin
  select * into v_clock from public.get_game_clock_v1();
  select * into v_guard from public.season_transition_boundary_guard_v1 where id=true;
  select * into v_closeout
    from control_center_private.tennis_season1_final_closeout_v1 where season_number=1;
  v_calendar:=control_center_private.verify_tennis_season2_calendar_v1();
  v_draws:=control_center_private.verify_tennis_season2_early_preparations_v1();

  v_calendar_core:=(
    control_center_private.tennis_expansion70_calendar_ok_v1(1) and
    control_center_private.tennis_expansion70_calendar_ok_v1(2) and
    (v_calendar#>>'{source,editions}')::integer=632 and
    (v_calendar#>>'{target,editions}')::integer=667 and
    (v_calendar#>>'{source,slots}')::integer=648 and
    (v_calendar#>>'{target,slots}')::integer=683 and
    (v_calendar#>>'{source,competitions}')::integer=1264 and
    (v_calendar#>>'{target,competitions}')::integer=1334 and
    (v_calendar#>>'{target,weeks}')::integer=52 and
    (v_calendar#>>'{target,categories}')::integer=10 and
    (v_calendar#>>'{issues,slot_mismatches}')::integer=0 and
    (v_calendar#>>'{issues,world_mismatches}')::integer=0 and
    (v_calendar#>>'{issues,bad_edition_statuses}')::integer=0 and
    (v_calendar#>>'{issues,bad_competition_statuses}')::integer=0
  );

  select count(*) filter(where end_absolute_day<=366),
         count(*) filter(where end_absolute_day>366)
    into v_tech_due,v_tech_carry
  from public.player_technical_sponsor_contracts where status='active';

  select count(*) filter(where end_absolute_day<=366),
         count(*) filter(where end_absolute_day>366)
    into v_main_due,v_main_carry
  from public.player_sponsor_contracts where status='active';

  select count(*) into v_singles from public.player_ranking_contributions
    where is_active and expires_absolute_day>366;
  select count(*) into v_doubles from public.player_doubles_ranking_contributions
    where is_active and expires_absolute_day>366;
  select count(*) into v_runs from control_center_private.tennis_season_transition_runs_v1;

  return jsonb_build_object(
    'as_of',clock_timestamp(),
    'source_season',1,'target_season',2,
    'game_clock_held',coalesce(
      v_guard.enabled and v_guard.source_season=1
      and v_clock.game_total_seconds=v_guard.stop_at_total_seconds
      and v_clock.speed_multiplier=0,false),
    'season1_closeout',jsonb_build_object(
      'completed',coalesce(v_closeout.final_matches=12 and v_closeout.ranking_cycles_processed=12,false),
      'final_matches',v_closeout.final_matches,
      'published_ranking_results',v_closeout.ranking_results_published),
    'season2_calendar',jsonb_build_object(
      'core_parity_verified',coalesce(v_calendar_core,false),
      'full_eligibility_certified',false,
      'details',v_calendar),
    'early_draws',v_draws,
    'sponsorships',jsonb_build_object(
      'technical_due_at_boundary',v_tech_due,'technical_carryover',v_tech_carry,
      'main_due_at_boundary',v_main_due,'main_carryover',v_main_carry,
      'verified_for_automatic_rollover',false),
    'ranking_carryover',jsonb_build_object(
      'active_singles_contributions_past_boundary',v_singles,
      'active_doubles_contributions_past_boundary',v_doubles,
      'automatic_rollover_certified',false),
    'migration',jsonb_build_object(
      'planned_or_historical_runs',v_runs,
      'step_runner_verified',false,'backup_and_restore_verified',false,
      'two_season_dry_run_verified',false,
      'player_finance_rollover_verified',false,
      'operator_approved',false,'execution_enabled',v_ready_to_run),
    'release_blockers',jsonb_build_array(
      'Full tournament draw eligibility and integration testing',
      'Verified migration step runner and crash-safe replay',
      'Full backup and restore test',
      'Sponsorship and financial rollover certification',
      'Isolated Season 1 to 2 and Season 2 to 3 dry runs',
      'Operator approval'
    )
  );
end
$function$;

CREATE OR REPLACE FUNCTION control_center_private.execute_tennis_season1_to2_atomic_v1(p_run_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SET search_path TO 'pg_catalog', 'public', 'control_center_private'
AS $function$
declare
 v_run record;
 v_clock public.game_clock%rowtype;
 v_game record;
 v_reg record;
 v_player record;
 v_after record;
 v_drift jsonb;
 v_tech_synced integer:=0;
 v_start timestamptz;
 v_missing integer;
 v_output jsonb;
begin
 -- The release gate is intentionally NOT certified at present and always denies
 -- execution. This routine is an implementation candidate, not production-approved.
 -- A transaction either completes every step or rolls back everything.
 perform pg_advisory_xact_lock(2026,1202);

 select * into v_run
 from control_center_private.tennis_season_transition_runs_v1
 where run_id=p_run_id for update;

 if not found or (v_run.source_season,v_run.target_season) is distinct from (1,2) then
   raise exception 'Unknown source/target season transition';
 end if;
 if v_run.status='completed' then
   raise exception 'This migration has already completed; cannot rerun';
 end if;

 perform control_center_private.assert_tennis_season1_to2_release_gate_v1(p_run_id);

 -- Approved release gate checks real evidence or one-time documented risk acceptance.
 -- Unperformed restore and two-season tests remain explicitly unverified.
 -- This lock prevents a competing invocation from cutting over simultaneously.
 select * into v_clock from public.game_clock where id=1 for update;
 if not found or v_clock.season<>1 or v_clock.is_paused=true then
   raise exception 'Source game clock is not in expected Season 1 safety-held state';
 end if;
 select * into v_game from public.get_game_clock_v1();
 if v_game.game_total_seconds<>31622399 or v_game.speed_multiplier<>0 then
   raise exception 'Season 1 boundary not held';
 end if;

 v_drift:=control_center_private.verify_tennis_season1_transition_baselines_v1(p_run_id);
 if (v_drift->>'all_unchanged')::boolean is distinct from true then
   raise exception 'Pre-transition snapshot baseline drift detected';
 end if;

 select count(*) into v_missing from control_center_private.tennis_season_transition_steps_v1
 where run_id=p_run_id;
 if v_missing<>13 then
   raise exception '13 journal steps required';
 end if;
 v_start:=clock_timestamp();

 update control_center_private.tennis_season_transition_runs_v1
 set status='running',started_at=v_start,
     preflight=coalesce(preflight,'{}'::jsonb) || jsonb_build_object('execution_preflight_snapshot',control_center_private.build_tennis_season2_migration_preflight_v1())
 where run_id=p_run_id and status='planned' and execution_enabled=true;
 if not found then
   raise exception 'Execution not enabled in the journal';
 end if;

 -- Season 1 has already closed and final ranking publication is committed.
 -- Season 2 ranking contributions are handled by the existing per-tournament
 -- defence/expiry engine; they must not reset at midnight.
 -- Player identity, skills, career balances, coin wallets and equipment remain.
 update control_center_private.tennis_season_transition_steps_v1
    set status='completed',updated_at=clock_timestamp(),
        details=details||jsonb_build_object('transaction','atomic','mode','verified_no_carryover_reset')
 where run_id=p_run_id
   and step_key in ('discover','lock','settle','snapshot','rankings',
                    'finance','development','identity','calendar');

 -- Resolve due technical sponsorships through the game's existing contract
 -- synchronizer using absolute day 366, preserving contracts crossing that day.
 -- Any failure or unintended change rolls back the entire transaction.
 for v_player in
   select distinct reg.player_id
   from control_center_private.tennis_season_transition_technical_contract_registry_v1 reg
   where reg.run_id=p_run_id
 loop
   perform public.sync_player_technical_sponsor_contracts_v1(v_player.player_id,366);
   v_tech_synced:=v_tech_synced+1;
 end loop;

 for v_reg in
  select reg.*,c.status as current_status,to_jsonb(c) as current_contract
  from control_center_private.tennis_season_transition_technical_contract_registry_v1 reg
  left join public.player_technical_sponsor_contracts c on c.id=reg.contract_id
  where reg.run_id=p_run_id
 loop
   if v_reg.handling='carryover_unchanged' and
      (v_reg.current_status is distinct from v_reg.original_status or
       v_reg.current_contract is distinct from v_reg.original_contract) then
     raise exception 'Protected crossing contract changed unexpectedly';
   end if;
   if v_reg.handling='complete_after_expiry' and v_reg.current_status<>'completed' then
     raise exception 'A due technical sponsorship was not settled';
   end if;
 end loop;

 update control_center_private.tennis_season_transition_steps_v1
   set status='completed',updated_at=clock_timestamp(),
       details=details||jsonb_build_object('contract_sync_players',v_tech_synced,
          'crossing_agreements_preserved',true)
 where run_id=p_run_id and step_key='contracts';

 -- Set the new season PAUSED at midnight (no live simulation or user action).
 -- Arm the next season's 23:59:59 guard BEFORE releasing the transaction.
 update public.game_clock set
    season=2,month=1,day=1,minute_of_day=0,
    real_anchor_at=clock_timestamp(),speed_multiplier=v_clock.speed_multiplier,
    is_paused=true,updated_at=clock_timestamp()
 where id=1 and season=1;
 if not found then
   raise exception 'Game clock season 1 cutover failed';
 end if;

 update public.season_transition_boundary_guard_v1 set
   source_season=2,stop_at_total_seconds=63244799,
   enabled=true,updated_at=clock_timestamp()
 where id=true and enabled and source_season=1
   and stop_at_total_seconds=31622399;
 if not found then
   raise exception 'Could not arm Season 2 boundary protection';
 end if;

 select * into v_after from public.get_game_clock_v1();
 if v_after.game_total_seconds<>31622400 then
    raise exception 'Post-cutover game clock did not hold Season 2 midnight';
 end if;
 if not exists(select 1 from public.game_clock where id=1 and season=2 and is_paused and speed_multiplier>0) then
    raise exception 'New game clock is not paused';
 end if;
 if (select count(*) from public.tournament_editions where season_number=2)<>667
   or (select count(*) from public.tournament_world_competitions wc
       join public.tournament_editions e on e.id=wc.tournament_edition_id
       where e.season_number=2)<>1334
   or (select count(*) from public.tournament_schedule_slots sl
       join public.tournament_editions e on e.id=sl.tournament_edition_id
       where e.season_number=2)<>683
   or not control_center_private.tennis_expansion70_calendar_ok_v1(1)
   or not control_center_private.tennis_expansion70_calendar_ok_v1(2) then
    raise exception 'Season 2 calendar changed during cutover';
 end if;

 update control_center_private.tennis_season_transition_steps_v1
 set status='completed',updated_at=clock_timestamp(),
     details=details||jsonb_build_object('season_2_paused',true,'effective_speed',0)
 where run_id=p_run_id and step_key in ('switch','postcheck','close');

 select count(*) into v_missing
 from control_center_private.tennis_season_transition_steps_v1
 where run_id=p_run_id and status<>'completed';
 if v_missing<>0 then
    raise exception 'Not all journal steps reached completed state';
 end if;

 update control_center_private.tennis_season_transition_runs_v1
    set status='completed',finished_at=clock_timestamp()
 where run_id=p_run_id;

 v_output:=jsonb_build_object(
   'status','completed_paused','source_season',1,'target_season',2,
   'season_2_time','January 1 00:00',
   'game_clock_running',false,
   'stored_speed_multiplier',v_clock.speed_multiplier,
   'tech_sponsor_players_synced',v_tech_synced,
   'steps_completed',13,
   'requires_separate_approved_resume',true
 );
 return v_output;
end
$function$;

CREATE OR REPLACE FUNCTION control_center_private.build_tennis_season2_step_preparation_v1()
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE
 SET search_path TO 'pg_catalog', 'public', 'control_center_private'
AS $function$
declare
 v_run record;
 v_preflight jsonb;
 v_baselines jsonb;
 v_recovery jsonb;
 v_reconciled jsonb;
 v_clock record;
 v_journal_test boolean:=false;
 v_combined_test boolean:=false;
 v_day1_test boolean:=false;
 v_guards integer:=0;
 v_held boolean:=false;
 v_closeout boolean:=false;
 v_calendar boolean:=false;
 v_originals boolean:=false;
 v_next_ready boolean:=false;
begin
 select * into v_run from control_center_private.tennis_season_transition_runs_v1
 where source_season=1 and target_season=2 order by created_at desc limit 1;
 if not found then return '{}'::jsonb;end if;

 v_preflight:=control_center_private.build_tennis_season2_migration_preflight_v1();
 v_baselines:=control_center_private.verify_tennis_season1_transition_baselines_v1(v_run.run_id);
 v_recovery:=control_center_private.audit_tennis_season2_week1_extended_recovery_v1();
 v_reconciled:=control_center_private.verify_tennis_season2_week1_reconciled_draws_v1();

 select * into v_clock from public.get_game_clock_v1();
 v_held:=coalesce(v_clock.game_total_seconds=31622399 and v_clock.speed_multiplier=0,false);
 v_closeout:=coalesce((v_preflight#>>'{season1_closeout,completed}')::boolean,false);
 v_calendar:=coalesce((v_preflight#>>'{season2_calendar,core_parity_verified}')::boolean,false);
 v_originals:=coalesce((v_recovery->>'all_original_sources_match')::boolean,false);
 v_next_ready:=coalesce((v_reconciled->>'ready_for_cutover')::boolean,false);

 select exists(select 1 from control_center_private.tennis_season_atomic_rehearsal_evidence_v1
   where run_id=v_run.run_id and scenario='positive_cutover_full_rollback'
     and status='passed' and rollback_confirmed)
 into v_journal_test;
 select exists(select 1 from control_center_private.tennis_season_atomic_rehearsal_evidence_v1
   where run_id=v_run.run_id and scenario='week1_recovery_and_cutover_combined_rollback'
     and status='passed' and rollback_confirmed)
 into v_combined_test;
 select exists(select 1 from control_center_private.tennis_season2_day1_finance_career_rehearsal_v1
   where run_id=v_run.run_id and scenario='day1_career_finance_staff_idempotency'
     and status='passed' and rolled_back)
 into v_day1_test;

 select count(*) into v_guards from cron.job
 where jobid=any(array[1,3,4,6,7,9,10,11,12,13,14,15,16,17,20,21,39,44,52,53,55,61,65])
   and command like '%get_game_clock_v1()%' and command like '%is_paused%';

 return jsonb_build_object(
 'discover',jsonb_build_object('label',case when v_closeout and v_calendar and v_held then 'Verified' else 'Needs review' end,
   'detail','Year-end clock, Season 1 closeout and Season 2 calendar checked'),
 'lock',jsonb_build_object('label',case when v_journal_test and v_guards=23 then 'Rehearsed' else 'Needs testing' end,
   'detail','Transactional lock and guarded processing tested; live lock not acquired'),
 'settle',jsonb_build_object('label',case when v_closeout then 'Closeout verified' else 'Not verified' end,
   'detail','Season 1 tournament and ranking closeout checked'),
 'snapshot',jsonb_build_object('label',case when v_run.backup_verified and v_run.restore_test_verified then 'Verified' else 'Backup/restore missing' end,
   'detail','Only an independently restorable backup and restore exercise satisfy this checkpoint'),
 'rankings',jsonb_build_object('label',
   case when coalesce((v_preflight#>>'{ranking_carryover,active_singles_contributions_past_boundary}')::integer,0)>0
    and coalesce((v_preflight#>>'{ranking_carryover,active_doubles_contributions_past_boundary}')::integer,0)>0
      then 'Continuity checked' else 'Needs testing' end,
   'detail','Active ATP/WTA ranking contributions checked; live rollover not run'),
 'contracts',jsonb_build_object('label',case when v_run.contracts_verified then 'Rollback test passed' else 'Needs testing' end,
   'detail','Sponsorship expiry and preserved contract terms tested without live changes'),
 'finance',jsonb_build_object('label',case when v_run.finance_verified and v_day1_test then 'Rollback test passed' else 'Needs testing' end,
   'detail','Day 1 finance, staff salary and idempotency verified in rollback test'),
 'development',jsonb_build_object('label',case when v_day1_test then 'Partially tested' else 'Not certified' end,
   'detail','Career-day processing tested; complete training, recovery and travel rollover not certified'),
 'identity',jsonb_build_object('label',
   case when coalesce((v_baselines->>'all_unchanged')::boolean,false) then 'Baseline checked' else 'Needs review' end,
   'detail','Player population and preserved assets need final post-migration checks'),
 'calendar',jsonb_build_object('label',
   case when v_next_ready then 'Reconciled' when v_calendar and v_originals then 'Calendar prepared' else 'Needs review' end,
   'detail',case when v_next_ready then 'Week 1 real human entries reconciled' else
    '667 editions, 683 slots and 1334 competitions ready; Week 1 real player choices pending' end),
 'switch',jsonb_build_object('label',case when v_journal_test then 'Rollback test passed' else 'Not verified' end,
   'detail','Season 2 paused cutover tested; production switch not performed'),
 'postcheck',jsonb_build_object('label',case when v_combined_test then 'Rehearsed' else 'Not certified' end,
   'detail','Post-cutover comparisons rehearsed; live postchecks await actual transition'),
 'close',jsonb_build_object('label',case when v_run.status='completed' then 'Completed' else 'Awaiting execution' end,
   'detail','Final migration report is written only after a successful live transition')
 );
end
$function$;

CREATE OR REPLACE FUNCTION control_center_private.tick_tennis_two_day_season_transition_v1()
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public', 'control_center_private'
AS $function$
DECLARE
  v_control control_center_private.tennis_season_maintenance_control_v1%rowtype;
  v_clock public.game_clock%rowtype;
  v_guard public.season_transition_boundary_guard_v1%rowtype;
  v_time bigint;
  v_run record;
BEGIN
  PERFORM pg_advisory_xact_lock(hashtextextended('tennis:two-day-season-transition',0));
  SELECT * INTO v_control FROM control_center_private.tennis_season_maintenance_control_v1 WHERE id=true FOR UPDATE;
  SELECT * INTO v_clock FROM public.game_clock WHERE id=1 FOR UPDATE;
  SELECT * INTO v_guard FROM public.season_transition_boundary_guard_v1 WHERE id=true;

  -- Activation is tied to the *next* real year-end guard, not a date in the
  -- current Season 2. The active game can never be accidentally re-migrated.
  IF v_control.status IN('off','announced') AND v_guard.enabled
     AND v_guard.source_season=v_clock.season THEN
    SELECT game_total_seconds INTO v_time FROM public.get_game_clock_v1();
    -- Prepare once before the earliest normal January entry window opens.
    -- The sentinel edition is created atomically with the whole manifest.
    IF v_time>=v_guard.stop_at_total_seconds-31*86400
       AND NOT EXISTS (
         SELECT 1 FROM public.tournament_editions e
         JOIN public.tournament_series s ON s.id=e.tournament_series_id
         WHERE e.season_number=v_clock.season+1 AND s.slug='expansion70-01'
       ) THEN
      PERFORM control_center_private.prepare_tennis_expansion70_calendar_v1(v_clock.season+1);
    END IF;
    IF v_time>=v_guard.stop_at_total_seconds THEN
      -- Only create expansion editions; never certify, switch or resume the game here.
      -- Week 4 is the earliest expansion event, protecting the existing early-entry workflow.
      PERFORM control_center_private.prepare_tennis_expansion70_calendar_v1(v_clock.season+1);
      UPDATE control_center_private.tennis_season_maintenance_control_v1
      SET status='active',source_season=v_clock.season,target_season=v_clock.season+1,
          starts_at=now(),planned_reopen_at=now()+interval '24 hours',
          revised_reopen_at=null,preseason_starts_at=null,preseason_ends_at=null,
          resumed_at=null,notice='We are migrating to the next season. Sign-in will reopen after the protected migration and verification window.',
          updated_at=now()
      WHERE id=true;
      RETURN jsonb_build_object('phase','migration_locked','source',v_clock.season,
        'expected_reopen_at',now()+interval '24 hours');
    END IF;
  END IF;

  -- Never move to preparation merely because the 24h timer expired.
  -- The operator's actual, approved runner MUST have completed the transition
  -- and the final postcheck, using the exact source/target pair from this run.
  IF v_control.status IN('active','extended')
     AND now()>=v_control.planned_reopen_at THEN
    SELECT r.run_id,r.status,r.finished_at,r.operator_approved,r.finance_verified,
           r.contracts_verified,r.execution_enabled
    INTO v_run
    FROM control_center_private.tennis_season_transition_runs_v1 r
    WHERE r.source_season=v_control.source_season
      AND r.target_season=v_control.target_season
      AND r.finished_at>=v_control.starts_at
      AND r.status='completed'
    ORDER BY r.finished_at DESC LIMIT 1;

    IF v_run.status='completed'
      AND v_run.finished_at>=v_control.starts_at
      AND v_run.operator_approved AND v_run.execution_enabled
      AND v_run.finance_verified AND v_run.contracts_verified
      AND v_clock.season=v_control.target_season
      AND control_center_private.tennis_expansion70_calendar_ok_v1(v_control.target_season)
      AND EXISTS(
        SELECT 1 FROM control_center_private.tennis_season_transition_steps_v1 s
        WHERE s.run_id=v_run.run_id AND s.step_key='postcheck' AND s.status='completed'
      )
    THEN
      -- Migrate/verify first, then grant 24 full real hours at Jan 1 00:00.
      UPDATE public.game_clock
      SET season=v_control.target_season,month=1,day=1,minute_of_day=0,
          is_paused=true,speed_multiplier=2,real_anchor_at=now(),updated_at=now()
      WHERE id=1;

      UPDATE public.season_transition_boundary_guard_v1
      SET source_season=v_control.target_season,
          stop_at_total_seconds=v_control.target_season::bigint*31622400-1,
          enabled=true,updated_at=now()
      WHERE id=true;

      UPDATE control_center_private.tennis_season_maintenance_control_v1
      SET status='preseason',preseason_starts_at=now(),
          preseason_ends_at=now()+interval '24 hours',
          notice='Welcome to the new season! The clock is paused for 24 real hours so you can prepare and apply for January tournaments.',
          updated_at=now()
      WHERE id=true;

      RETURN jsonb_build_object('phase','preseason','target',v_control.target_season,
        'clock_resumes_at',now()+interval '24 hours');
    END IF;
    RETURN jsonb_build_object('phase','migration_delayed',
      'expected_reopen_at',v_control.planned_reopen_at,
      'reason','waiting_for_verified_completion_and_postcheck');
  END IF;

  IF v_control.status='preseason' AND now()>=v_control.preseason_ends_at THEN
    IF v_clock.season<>v_control.target_season THEN
      RAISE EXCEPTION 'Cannot resume: active game-clock season % is not expected season %',
        v_clock.season,v_control.target_season;
    END IF;
    UPDATE public.game_clock SET is_paused=false,speed_multiplier=2,
      real_anchor_at=now(),updated_at=now() WHERE id=1;
    UPDATE control_center_private.tennis_season_maintenance_control_v1
    SET status='off',resumed_at=now(),notice=null,updated_at=now() WHERE id=true;
    RETURN jsonb_build_object('phase','playing','speed',2,'season',v_control.target_season);
  END IF;
  RETURN jsonb_build_object('phase',v_control.status);
END
$function$;


-- Activate atomically with the compatibility patch. Inactive is not a lifecycle gate.
UPDATE public.tournament_series s SET is_active=true
FROM control_center_private.tennis_expansion70_manifest_v1 m WHERE s.slug=m.slug;
DO $post$
BEGIN
 IF (SELECT count(*) FROM public.tournament_series WHERE slug LIKE 'expansion70-%' AND is_active AND logo_url='/tournament-logos/expansion70/'||slug||'.webp')<>70
 OR (SELECT count(*) FROM public.tournament_prize_pools p JOIN public.tournament_series s ON s.id=p.tournament_series_id WHERE s.slug LIKE 'expansion70-%')<>70
 OR (SELECT count(*) FROM public.tournament_prize_payouts p JOIN public.tournament_series s ON s.id=p.tournament_series_id WHERE s.slug LIKE 'expansion70-%')<>560
 OR (SELECT count(*) FROM public.tournament_editions e JOIN public.tournament_series s ON s.id=e.tournament_series_id WHERE s.slug LIKE 'expansion70-%' AND e.status='scheduled')<>105
 OR (SELECT count(*) FROM public.tournament_world_competitions c JOIN public.tournament_editions e ON e.id=c.tournament_edition_id JOIN public.tournament_series s ON s.id=e.tournament_series_id WHERE s.slug LIKE 'expansion70-%' AND c.status='scheduled')<>210
 OR (control_center_private.verify_tennis_season2_calendar_v1()->>'coverage_verified')::boolean IS DISTINCT FROM true
 THEN RAISE EXCEPTION 'Expansion release postcheck failed'; END IF;
END $post$;
SELECT control_center_private.verify_tennis_season2_calendar_v1() AS release_calendar;
-- SAFE DEFAULT. A separately approved production copy must explicitly end in COMMIT.
ROLLBACK;
