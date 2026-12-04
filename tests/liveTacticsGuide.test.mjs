import test from 'node:test'
import assert from 'node:assert/strict'
import {readFileSync} from 'node:fs'
import {getLiveTacticsGuide,tacticalOptions} from '../src/content/liveTacticsGuide.ts'
import {liveMatchText} from '../src/content/liveMatchCopy.ts'
const locales=['en','de','sr','fr','es','it','pt','ru']
const keys=Object.keys(tacticalOptions)
test('all eight languages expose the identical nine groups and 34 canonical values with complete descriptions',()=>{
 for(const locale of locales){
  const g=getLiveTacticsGuide(locale)
  assert.deepEqual(g.groups.map(x=>x.key),keys)
  assert.equal(g.groups.flatMap(x=>x.entries).length,34)
  for(const group of g.groups){
   assert.deepEqual(group.entries.map(x=>x.value),tacticalOptions[group.key])
   for(const e of group.entries)for(const k of ['label','positive','negative','fact'])assert.ok(e[k]?.trim(),locale+' '+group.key+' '+e.value+' '+k)
  }
  for(const key of ['Hold for 3 seconds to see tactical effects','Apply next-game tactics','Hide skill comparison','Live statistics & player condition'])assert.ok(liveMatchText(locale,key))
  if(locale!=='en')assert.notEqual(liveMatchText(locale,'Hold for 3 seconds to see tactical effects'),liveMatchText('en','Hold for 3 seconds to see tactical effects'))
 }
})
test('disclosure has three second timeout and cancellation and cannot call coaching RPC',()=>{
 const info=readFileSync(new URL('../src/components/tournament/AceTacticInfo.tsx',import.meta.url),'utf8')
 assert.match(info,/TACTICS_INFO_HOLD_MS = 3000/)
 for(const event of ['onPointerUp','onPointerCancel','onLostPointerCapture','onBlur','visibilitychange'])assert.ok(info.includes(event))
 assert.doesNotMatch(info,/supabase|ace_live_coach_v1/)
 const panel=readFileSync(new URL('../src/components/tournament/AceLivePanel.tsx',import.meta.url),'utf8')
 assert.match(panel,/value=\{v.value\}/)
 assert.match(panel,/p_patch:patch/)
})

test('recent interface labels overlay without deleting older translation keys',async()=>{
 const {withRecentInterface}=await import('../src/i18n/recent-interface.ts')
 for(const locale of locales){
  const copy=withRecentInterface(locale,{overviewPage:{keep:'ok'},equipmentPage:{ui:{marketplace:{keep:'ok'}}}})
  assert.equal(copy.overviewPage.keep,'ok')
  assert.equal(copy.equipmentPage.ui.marketplace.keep,'ok')
  for(const key of ['liveMatch','openNextMatch'])assert.ok(copy.overviewPage[key])
  for(const key of ['sponsoredOnly','noSponsoredEquipment'])assert.ok(copy.equipmentPage.ui.marketplace[key])
  if(locale!=='en')assert.notEqual(copy.equipmentPage.ui.marketplace.sponsoredOnly,'Sponsored equipment only')
 }
})
test('actual manual registers every locale, preserves chapter IDs and includes all 34 entries',async()=>{
 const {build}=await import('esbuild')
 const result=await build({entryPoints:['src/content/manual/index.ts'],bundle:true,platform:'node',format:'esm',write:false})
 const {getGameManual}=await import('data:text/javascript;base64,'+Buffer.from(result.outputFiles[0].text).toString('base64'))
 const ids=getGameManual('en').chapters.map(c=>c.id)
 assert.equal(new Set(ids).size,ids.length)
 for(const locale of locales){
  const manual=getGameManual(locale),guide=getLiveTacticsGuide(locale)
  assert.equal(manual.meta.locale,locale)
  assert.deepEqual(manual.chapters.map(c=>c.id),ids)
  const match=manual.chapters.find(c=>c.id==='matches')
  for(const group of guide.groups){
   const section=match.sections.find(s=>s.title===group.label&&s.table)
   assert.deepEqual(section?.table?.rows,group.entries.map(e=>[e.label,e.positive,e.negative,e.fact]))
  }
  for(const [id,title] of [['overview','overview'],['equipment','equipment'],['preferences-support','preferences']])assert.ok(manual.chapters.find(c=>c.id===id).sections.length>=getGameManual('en').chapters.find(c=>c.id===id).sections.length-3,title)
 }
})

test('one central information disclosure, never inside individual tactics dropdowns',()=>{
 const panel=readFileSync(new URL('../src/components/tournament/AceLivePanel.tsx',import.meta.url),'utf8')
 const info=readFileSync(new URL('../src/components/tournament/AceTacticInfo.tsx',import.meta.url),'utf8')
 assert.equal((panel.match(/<AceTacticInfo\b/g)??[]).length,1)
 const header=panel.slice(panel.indexOf('className="tlg-ace-coaching-header"'),panel.indexOf('className="tlg-ace-tactic-grid"'))
 assert.match(header,/<AceTacticInfo\b/)
 const grid=panel.slice(panel.indexOf('className="tlg-ace-tactic-grid"'),panel.indexOf('className="tlg-ace-coaching-footer"'))
 assert.doesNotMatch(grid,/AceTacticInfo|tlg-ace-tactic-details|tlg-ace-tactic-hint/)
 assert.match(info,/guide\.groups\.map\(group=>/)
 assert.match(info,/group\.entries\.map\(entry=>/)
 assert.match(info,/open&&<div/)
})
