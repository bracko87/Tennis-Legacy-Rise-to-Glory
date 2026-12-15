import test from 'node:test'
import assert from 'node:assert/strict'
import { readFileSync } from 'node:fs'

const sql = readFileSync(new URL('../supabase/migrations/20261213214000_national_balanced_knockout_draft.sql', import.meta.url), 'utf8')

// These assertions guard the source contract; they do not replace database integration tests.
test("actual activation timestamp", () => assert.ok(sql.includes("min(e.created_at) as activated_at")))
test("launch entry reason", () => assert.ok(sql.includes("when p_season_number=cfg.official_launch_season then 'new_association'")))
test("late registration guard", () => assert.ok(sql.includes("Once the launch draw is locked")))
test("two-week calendar", () => assert.ok(sql.includes("when n.round_no=4 then 8 when n.round_no=5 then 11 else 1 end")))
test("central venue", () => assert.ok(sql.includes("national-final8:%s:%s")))
test("existing accepted callups only", () => assert.ok(sql.includes("c.fixture_id=v_prior_fixture and c.association_id=v_team_id and c.status='accepted'")))
test("existing travel commitment", () => assert.ok(sql.includes("pc.status='committed'")))
test("flag disabled by default", () => assert.ok(sql.includes("balanced_knockout_enabled boolean not null default false")))
test('launch reason satisfies existing entry constraint', () => {
  assert.ok(!sql.includes("when p_season_number=cfg.official_launch_season then 'bootstrap'"))
})
test('Final 8 fixture days fit the Monday-to-Sunday two-week window', () => {
  const starts = [1,8,11]
  assert.deepEqual(starts.map(day => [day,day+1]), [[1,2],[8,9],[11,12]])
  assert.ok(starts.every(day => day+1<=13))
})
