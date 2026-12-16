import assert from 'node:assert/strict'
import { test } from 'node:test'
import { readFile } from 'node:fs/promises'
import { PAGE_SIZE, pageForRank, pageFromSearch, resolveDefaultRankingPage } from '../src/lib/rankingPagination.mjs'

test('ranking positions map to the correct 50-player page at boundaries', () => {
  for (const [rank, page] of [[1,0],[50,0],[51,1],[200,3],[201,4],[220,4],[250,4],[251,5],[1001,20]]) {
    assert.equal(pageForRank(rank), page)
    assert.equal(page * PAGE_SIZE + 1 <= rank && rank <= (page + 1) * PAGE_SIZE, true)
  }
  assert.equal(pageForRank('220'), 4)
  for (const value of [null,undefined,0,-1,'bad',3.2,true]) assert.equal(pageForRank(value), null)
})

test('no URL page triggers auto-position; explicit page one remains manual', () => {
  assert.equal(pageFromSearch(null), null)
  for (const value of ['','0','-1','1abc','1.5','999999999999999999999']) assert.equal(pageFromSearch(value), null)
  assert.equal(pageFromSearch('1'), 0)
  assert.equal(pageFromSearch('5'), 4)
})

test('singles rank opens exact page without scanning ATP or WTA rankings', async () => {
  for (const playerId of ['atp-fixture','wta-fixture']) {
    assert.equal(await resolveDefaultRankingPage({playerId,discipline:'singles',fetchSinglesRank:async()=>220,fetchRows:async()=>assert.fail('unnecessary list scan')}),4)
  }
})

test('doubles uses its own standings rather than singles rank', async () => {
  const calls=[]
  const page=await resolveDefaultRankingPage({playerId:'own',discipline:'doubles',fetchSinglesRank:async()=>assert.fail('singles rank used for doubles'),fetchRows:async(offset,limit)=>{
    calls.push([offset,limit])
    return Array.from({length:100},(_,i)=>({player_id:offset+i===219?'own':'other-'+(offset+i),rank_position:offset+i+1}))
  }})
  assert.equal(page,4)
  assert.deepEqual(calls,[[0,100],[100,100],[200,100]])
})

test('unranked player opens page one; unavailable profile falls back to rankings', async () => {
  assert.equal(await resolveDefaultRankingPage({playerId:'own',discipline:'singles',fetchSinglesRank:async()=>null,fetchRows:async()=>[]}),0)
  assert.equal(await resolveDefaultRankingPage({playerId:'own',discipline:'singles',fetchSinglesRank:async()=>{throw new Error('profile unavailable')},fetchRows:async()=>[{player_id:'own',rank_position:3}]}),0)
})

test('cancelled navigation stops lookup and cannot publish old position', async () => {
  const controller=new AbortController()
  let calls=0
  assert.equal(await resolveDefaultRankingPage({playerId:'own',discipline:'doubles',signal:controller.signal,fetchRows:async()=>{
    calls++; controller.abort()
    return Array.from({length:100},(_,i)=>({player_id:'other-'+i,rank_position:i+1}))
  }}),0)
  assert.equal(calls,1)
})

test('screen only resolves defaults, stores explicit pages and preserves profile return state', async () => {
  const source=await readFile(new URL('../src/pages/dashboard/Rankings.tsx',import.meta.url),'utf8')
  assert.match(source,/if \(requestedPage !== null\) \{\s*void loadRankings\(signal\)/)
  assert.match(source,/next\.set\('page', String\(safePage \+ 1\)\)/)
  assert.match(source,/next\.set\('page', String\(defaultPage \+ 1\)\)/)
  assert.match(source,/replace: true, state: location\.state/)
  assert.match(source,/p_offset: page \* PAGE_SIZE/)
  assert.match(source,/return \(\) => controller\.abort\(\)/)
  assert.match(source,/tlg-live-ranking-row-own/)
})

test('national election and other decorative strips are removed, while active state remains visible', async () => {
  const national=await readFile(new URL('../src/styles/national-team.css',import.meta.url),'utf8')
  const active=national.match(/\.nt-election-phase\.active\s*\{([^}]+)\}/)?.[1]
  assert.ok(active)
  assert.match(active,/background:\s*#eef7fd/)
  assert.match(active,/border-color:\s*#9fc9e4/)
  assert.doesNotMatch(active,/box-shadow:\s*inset/)
  const dashboard=await readFile(new URL('../src/styles/dashboard-v3.css',import.meta.url),'utf8')
  assert.doesNotMatch(dashboard,/\.tlg-v2-nav-link-active::before|\.tlg-v2-command::before/)
  const overview=await readFile(new URL('../src/styles/overview-dashboard.css',import.meta.url),'utf8')
  assert.doesNotMatch(overview,/\.tlg-overview-ranking-protection-head::before/)
  const health=await readFile(new URL('../src/styles/health-condition-colors.css',import.meta.url),'utf8')
  assert.doesNotMatch(health,/\.tlg-health-condition-strip article::before/)
  assert.match(health,/\.metric-danger\s*\{[^}]*background: #fff5f4/)
})
