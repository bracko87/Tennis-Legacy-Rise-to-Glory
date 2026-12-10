import test from 'node:test'
import assert from 'node:assert/strict'
import {readFileSync} from 'node:fs'
const src=readFileSync(new URL('../src/i18n/financialRecovery.ts',import.meta.url),'utf8')
const data=JSON.parse(src.match(/const translations = (\{[\s\S]+?\}) as const/)[1])
test('all eight configured languages and event placeholders match',()=>{
 assert.deepEqual(Object.keys(data).sort(),['de','en','es','fr','it','pt','ru','sr'])
 for(const [locale,d] of Object.entries(data)){
  assert.equal(d.ui.length,data.en.ui.length,locale)
  assert.equal(d.codes.length,11,locale)
  assert.equal(d.events.length,17,locale)
  const placeholders=s=>Array.from(s.matchAll(/\{\{(\w+)\}\}/g),m=>m[1]).sort()
  d.events.forEach((v,i)=>assert.deepEqual(placeholders(v.join(' ')),placeholders(data.en.events[i].join(' ')),locale+':'+i))
 }
})
