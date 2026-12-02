import test from 'node:test'
import assert from 'node:assert/strict'
import { execFileSync } from 'node:child_process'
import { mkdtempSync, rmSync, readFileSync } from 'node:fs'
import { tmpdir } from 'node:os'
import { join } from 'node:path'
import { resolveGameVersion } from '../scripts/game-version.mjs'
test('version increments per first-parent revision and is deterministic on rebuild',()=>{
 const cwd=mkdtempSync(join(tmpdir(),'tlg-version-'))
 const git=(...args)=>execFileSync('git',args,{cwd,encoding:'utf8',stdio:['ignore','pipe','pipe']}).trim()
 try {
  git('init','-b','main')
  git('config','user.name','Version Test')
  git('config','user.email','version-test@example.invalid')
  git('commit','--allow-empty','-m','baseline')
  const baseline=git('rev-parse','HEAD')
  const opts={cwd,baseline,production:true}
  assert.equal(resolveGameVersion(opts).label,'v1.1.9')
  git('commit','--allow-empty','-m','change one')
  assert.equal(resolveGameVersion(opts).label,'v1.1.10')
  const first=resolveGameVersion(opts)
  assert.deepEqual(resolveGameVersion(opts),first)
  git('switch','-c','review')
  git('commit','--allow-empty','-m','review change 1')
  git('commit','--allow-empty','-m','review change 2')
  git('switch','main')
  git('merge','--no-ff','review','-m','merge review')
  assert.equal(resolveGameVersion(opts).label,'v1.1.11')
  for(let patch=12;patch<=19;patch++) {
   git('commit','--allow-empty','-m',`change ${patch}`)
   assert.equal(resolveGameVersion(opts).label,`v1.1.${patch}`)
  }
  git('commit','--allow-empty','-m','minor rollover')
  assert.equal(resolveGameVersion(opts).label,'v1.2.0')
  git('commit','--allow-empty','-m','next patch')
  assert.equal(resolveGameVersion(opts).label,'v1.2.1')
  for(let patch=2;patch<=19;patch++) {
   git('commit','--allow-empty','-m',`second minor patch ${patch}`)
   assert.equal(resolveGameVersion(opts).label,`v1.2.${patch}`)
  }
  git('commit','--allow-empty','-m','second minor rollover')
  assert.equal(resolveGameVersion(opts).label,'v1.3.0')
  assert.throws(()=>resolveGameVersion({...opts,baseline:'0'.repeat(40)}),/full Git checkout/)
  assert.match(resolveGameVersion({...opts,production:false,baseline:'0'.repeat(40)}).label,/-dev$/)
 } finally { rmSync(cwd,{recursive:true,force:true}) }
})
test('sidebar always renders the generated version including collapsed mode',()=>{
 const source=readFileSync(new URL('../src/components/layout/GameSidebar.tsx',import.meta.url),'utf8')
 assert.match(source,/className="tlg-v6-version"/)
 assert.match(source,/collapseNav \? GAME_VERSION_LABEL : t\('nav.version'/)
 assert.doesNotMatch(source,/!collapseNav\s*&&\s*<div className="tlg-v6-version"/)
 const css=readFileSync(new URL('../src/styles/dashboard-v6.css',import.meta.url),'utf8')
 assert.match(css,/\.tlg-v2-sidebar-collapsed \.tlg-v6-version\s*\{/)
})
