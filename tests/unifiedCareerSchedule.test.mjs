import test from 'node:test'
import assert from 'node:assert/strict'
import { readFileSync } from 'node:fs'

const read = path => readFileSync(new URL('../' + path, import.meta.url), 'utf8')
const calendar = read('supabase/migrations/20261211161000_restore_doubles_calendar_activity.sql')
const overview = read('supabase/migrations/20261211161100_unified_overview_tournament_schedule.sql')
const calendarUI = read('src/pages/dashboard/Calendar.tsx')
const overviewUI = read('src/pages/dashboard/Overview.tsx')
const extras = read('src/components/dashboard/NextTournamentExtras.tsx')
const travel = read('supabase/migrations/20261204160837_doubles_aware_tournament_travel_v1.sql')

test('calendar retains singles, national, travel and doubles projections', () => {
  for (const source of ['base_rows','travel_rows','accepted_rows','confirmed_rows','predicted_rows','doubles_confirmed','doubles_accepted','doubles_predicted','national_rows'])
    assert.match(calendar, new RegExp('select \\* from ' + source))
  assert.match(calendar, /m\.scheduled_start_minute/)
  assert.match(calendar, /'doubles_tournament_live'/)
  assert.match(calendar, /'doubles_tournament_completed'/)
  assert.match(calendar, /t\.status='active'/)
  assert.match(calendar, /not exists\(select 1 from doubles_own m where m\.team_id=t\.team_id\)/)
  assert.match(calendar, /l\.arrival_absolute_day<=g\.abs_day/)
  assert.match(calendar, /public\.player_tournament_commitment_unresolved_v1\(v_player_id,wc\.id::text\)/)
  assert.doesNotMatch(calendar, /\b(?:update|insert into|delete from)\s+public\.player_daily_activity/i)
})

test('overview considers both disciplines and preserves existing dashboard information', () => {
  assert.match(overview, /FROM public\.tournament_entries e/)
  assert.match(overview, /FROM public\.tournament_doubles_teams t/)
  assert.match(overview, /bool_or\(e\.singles\) singles,bool_or\(e\.doubles\) doubles/)
  assert.match(overview, /WHEN c\.singles AND c\.doubles THEN 'both'/)
  assert.match(overview, /ORDER BY c\.next_day/)
  assert.match(overview, /m\.status IN \('scheduled','in_progress'\)/)
  assert.match(overview, /'opponent_team_name'/)
  assert.match(overview, /'partner_name'/)
  assert.match(overview, /v_base := public\.get_overview_dashboard_v1\(\)/)
  assert.match(overview, /'\{game_news\}'/)
})

test('calendar and homepage display and link doubles without singles-opponent assumptions', () => {
  assert.match(calendarUI, /doubles_tournament_live/)
  assert.match(calendarUI, /doubles_tournament_accepted/)
  assert.match(calendarUI, /doubles_tournament_predicted/)
  assert.match(calendarUI, /dayActivities\.map\(/)
  assert.match(calendarUI, /'tlg-calendar-day-both-disciplines'/)
  assert.match(overviewUI, /doublesMatch \|\|/)
  assert.match(overviewUI, /get_tournament_doubles_draw_v1/)
  assert.match(overviewUI, /tournament_doubles_matches/)
  assert.match(overviewUI, /NextDoublesTournamentExtras/)
  assert.match(extras, /announced_team_prize_pool_usd/)
  assert.match(extras, /get_tournament_doubles_hub_v1/)
})

test('existing travel implementation merges same-event stays and anchors to either discipline', () => {
  assert.match(travel, /select \* from tournaments union all select \* from doubles_stays/)
  assert.match(travel, /group by u\.commitment_type,u\.reference_id,u\.city/)
  assert.match(travel, /public\.player_tournament_commitment_unresolved_v1\(new\.player_id,new\.source_reference_id\)/)
  assert.match(travel, /first_doubles_match_id=case when fm\.doubles/)
  assert.match(travel, /PERFORM public\.rebuild_player_travel_plan_v1\(pid\)/)
})
