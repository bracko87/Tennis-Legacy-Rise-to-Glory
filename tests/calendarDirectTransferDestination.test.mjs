import test from 'node:test'
import assert from 'node:assert/strict'
import { readFileSync } from 'node:fs'
const sql=readFileSync(new URL('../supabase/migrations/20261210095200_calendar_direct_transfer_destination.sql',import.meta.url),'utf8')
const ui=readFileSync(new URL('../src/pages/dashboard/Calendar.tsx',import.meta.url),'utf8')
const css=readFileSync(new URL('../src/styles/calendar-player-activity.css',import.meta.url),'utf8')
test('direct destination idle days are projected without changing training activities',()=>{
  assert.match(sql,/l\.arrival_absolute_day<=g\.abs_day/)
  assert.match(sql,/x\.departure_absolute_day<=g\.abs_day/)
  assert.match(sql,/x\.status in \('planned','completed'\)/)
  assert.match(sql,/l\.source_location_type='tournament' and l\.destination_location_type='tournament'/)
  assert.match(sql,/c\.activity_type<>'home'/)
  assert.match(sql,/c\.activity_type='home' and exists/)
  assert.doesNotMatch(sql,/\b(?:update|insert into|delete from)\s+public\.player_daily_activity/i)
  assert.match(ui,/activity === 'away'/)
  assert.match(css,/\.tlg-calendar-day-away/)
})
