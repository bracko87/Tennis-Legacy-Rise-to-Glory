import { build } from 'esbuild'
import http from 'node:http'
import path from 'node:path'
import {fileURLToPath,pathToFileURL} from 'node:url'
import assert from 'node:assert/strict'
import {readFileSync} from 'node:fs'
const dir=path.dirname(fileURLToPath(import.meta.url)),root=path.resolve(dir,'../..')
const fixture=path.join(dir,'native-preview-fixtures.ts')
const fixtureExport=name=>`export { ${name} } from ${JSON.stringify(fixture)}`
const empty='export default function DisabledFeature(){return null}'
const stubs=new Map([
 ['src/auth/AuthContext',fixtureExport('useAuth')],
 ['src/hooks/useGameClock',fixtureExport('useGameClock')],
 ['src/hooks/usePremiumTournamentWatchlist',fixtureExport('usePremiumTournamentWatchlist')],
 ['src/lib/supabase',fixtureExport('supabase')],
 ['src/components/premium/TournamentPlanningIntelligence',empty],
 ['src/components/premium/PremiumTournamentWatchlist',empty],
 ['src/components/premium/PremiumSeasonPlanning',empty],
 ['src/components/game/CalendarTravelRescheduleDialog',empty],
 ['src/components/layout/GameLayout','export default function LocalLayout({children}){return <>{children}</>}'],
 ['src/components/common/CountryFlag','export default function LocalFlag({countryCode,countryName}){return <span role="img" aria-label={countryName+" flag"}>{[...countryCode].map(c=>String.fromCodePoint(127397+c.charCodeAt(0))).join("")}</span>}'],
])
export async function makePreview() {
  const used=new Set()
  const result=await build({absWorkingDir:root,entryPoints:[path.join(dir,'native-preview.tsx')],bundle:true,format:'esm',target:'es2022',jsx:'automatic',write:false,outdir:'native-preview-output',metafile:true,
    define:{'process.env.NODE_ENV':'"production"'},loader:{'.png':'dataurl','.jpg':'dataurl','.webp':'dataurl','.svg':'dataurl','.woff2':'dataurl'},
    plugins:[{name:'read-only-preview',setup(b){
      b.onResolve({filter:/^\./},args=>{
        const rel=path.relative(root,path.resolve(args.resolveDir,args.path)).split(path.sep).join('/').replace(/\.[jt]sx?$/,'')
        if(stubs.has(rel)){used.add(rel);return {path:rel,namespace:'fixture'}}
      })
      b.onLoad({filter:/.*/,namespace:'fixture'},args=>({contents:stubs.get(args.path),loader:'jsx',resolveDir:root}))
    }}]})
  for(const key of stubs.keys())assert(used.has(key),'Missing isolation stub: '+key)
  const inputs=Object.keys(result.metafile.inputs)
  assert(inputs.some(p=>p.endsWith('src/pages/dashboard/Calendar.tsx')),'Native calendar not bundled')
  assert(inputs.some(p=>p.endsWith('src/components/game/TabbedModulePage.tsx')),'Native tabs not bundled')
  assert(!inputs.some(p=>p.includes('@supabase/')||/src\/(auth\/AuthContext|lib\/supabase|components\/layout\/GameLayout)\.tsx?$/.test(p)),'Live backend included')
  const js=result.outputFiles.find(f=>f.path.endsWith('.js')).contents
  const css=result.outputFiles.find(f=>f.path.endsWith('.css')).contents
  const html='<!doctype html><html lang="en"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1"><title>Tennis Legacy native calendar preview</title><link rel="stylesheet" href="/preview.css"></head><body><div id="root"></div><script type="module" src="/preview.js"></script></body></html>'
  const files=new Map([['/',[html,'text/html']],['/preview.js',[js,'text/javascript']],['/preview.css',[css,'text/css']]])
  const logos=JSON.parse(readFileSync(path.join(dir,'logo-manifest.json'),'utf8'))
  assert.equal(logos.length,70)
  for(const item of logos){
    assert.match(item.slug,/^expansion70-(0[1-9]|[1-6][0-9]|70)$/)
    assert.equal(item.logo_url,'/tournament-logos/expansion70/'+item.slug+'.webp')
    files.set(item.logo_url,[readFileSync(path.join(root,'public',item.logo_url)),'image/webp'])
  }
  return files
}
export async function startPreview(port=5188){
  const files=await makePreview()
  const server=http.createServer((req,res)=>{
    res.setHeader('Content-Security-Policy',"default-src 'none'; script-src 'self'; style-src 'self' 'unsafe-inline'; connect-src 'none'; img-src 'self' data:; font-src 'self' data:; form-action 'none'; base-uri 'none'; frame-ancestors 'none'")
    res.setHeader('Cache-Control','no-store');res.setHeader('X-Content-Type-Options','nosniff')
    if(!['GET','HEAD'].includes(req.method)){res.writeHead(405);res.end('Read-only preview');return}
    const actual=server.address().port
    if(!['127.0.0.1:'+actual,'localhost:'+actual].includes(req.headers.host)){res.writeHead(403);res.end('Local only');return}
    const file=files.get(req.url)
    if(!file){res.writeHead(404);res.end('Not found');return}
    res.writeHead(200,{'Content-Type':file[1]+'; charset=utf-8'});res.end(req.method==='HEAD'?undefined:file[0])
  })
  await new Promise((resolve,reject)=>{server.once('error',reject);server.listen(port,'127.0.0.1',resolve)})
  return server
}
if(process.argv[1] && import.meta.url===pathToFileURL(path.resolve(process.argv[1])).href){
  if(process.argv.includes('--test')){await makePreview();console.log('PASS: actual Calendar.tsx bundled with local-only fixture stubs; no live auth/backend modules')}
  else {const server=await startPreview();console.log('Native calendar preview: http://127.0.0.1:'+server.address().port)}
}
