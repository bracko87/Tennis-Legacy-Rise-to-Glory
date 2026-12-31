-- Review-only compatibility patch. Fail before any replacement on production definition drift.
-- Normalize CRLF to LF only: Windows checkouts may preserve line endings inside dollar quotes,
-- while pg_get_functiondef emits LF in generated headers. All other characters remain exact.
DO $guard$
BEGIN
 IF current_database()<>'tennis_expansion70_test' THEN RAISE EXCEPTION 'Private test database required'; END IF;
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
