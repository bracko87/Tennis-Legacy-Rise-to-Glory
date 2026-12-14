import assert from 'node:assert/strict'
import {build} from 'esbuild'
import {createRequire} from 'node:module'
import {createServer} from 'node:http'
import {mkdtemp,readFile,rm} from 'node:fs/promises'
import {tmpdir} from 'node:os'
import {join,resolve} from 'node:path'
const dir=await mkdtemp(join(tmpdir(),'notification-center-'))
const require=createRequire(import.meta.url)
const {chromium}=require('/tmp/tvc-browser-tools/node_modules/playwright')
let server,browser
try{
 await build({entryPoints:['tests/browser/notification-center-harness.tsx'],outfile:join(dir,'app.js'),bundle:true,format:'iife',jsx:'automatic',define:{__TL_VOTE_REWARDS__:'true',__TL_VOTE_PREVIEW__:'false'},loader:{'.css':'css'},logLevel:'warning',plugins:[{name:'isolated-fixture',setup(b){
  b.onResolve({filter:/(AuthContext|useCommerce|useGuestTrialDisplay|useUnreadNotificationCount|LocalizationProvider|supabase)$/},()=>({path:resolve('tests/browser/notification-center-fixture.ts')}));
  b.onResolve({filter:/GameLayout$/},()=>({path:resolve('tests/browser/notification-center-layout.tsx')}));
 }}]})
 server=createServer(async(req,res)=>{try{
  const path=new URL(req.url,'http://127.0.0.1').pathname
  if(path==='/app.js'||path==='/app.css'){res.setHeader('Content-Type',path.endsWith('.js')?'text/javascript':'text/css');res.end(await readFile(join(dir,path.slice(1))))}
  else {res.setHeader('Content-Type','text/html');res.end('<!doctype html><html><head><meta name="viewport" content="width=device-width,initial-scale=1"><link rel="stylesheet" href="/app.css"><style>*{box-sizing:border-box}body{margin:0;font:14px Arial,sans-serif}</style></head><body><div id="root"></div><script src="/app.js"></script></body></html>')}
 }catch{res.statusCode=404;res.end()}})
 await new Promise(ok=>server.listen(0,'127.0.0.1',ok))
 const base='http://127.0.0.1:'+server.address().port
 browser=await chromium.launch({headless:true})
 const ctx=await browser.newContext({viewport:{width:1440,height:1000}})
 await ctx.route('**/*',r=>new URL(r.request().url()).origin===base?r.continue():r.abort())
 const page=await ctx.newPage();page.setDefaultTimeout(15000)
 const errors=[];page.on('pageerror',e=>errors.push(String(e)))
 await page.goto(base+'/game/notifications')
 const vote=page.locator('.tlg-notification-item').filter({hasText:'Challenge activated'})
 await vote.getByRole('button',{name:'Challenge activated',exact:true}).waitFor()
 assert.equal(await page.locator('.tlg-notification-row-actions button:not(.tlg-notification-expand)').count(),0,'collapsed rows expose only Details')
 assert.equal(await vote.getByRole('button',{name:'Open Voting Challenge',exact:true}).count(),0)
 await page.getByRole('tab',{name:/Unread/}).click()
 await vote.getByRole('button',{name:'Challenge activated',exact:true}).click()
 await vote.getByRole('heading',{name:'What happened',exact:true}).waitFor()
 await vote.getByRole('heading',{name:'What you can do next',exact:true}).waitFor()
 await vote.getByText('Event details',{exact:true}).waitFor()
 await vote.getByText('Read',{exact:true}).waitFor()
 const left=await vote.locator('.tlg-notification-narrative').boundingBox(),right=await vote.locator('.tlg-notification-facts').boundingBox()
 assert.ok(right.x>left.x+left.width-2,'desktop columns must be side by side')
 assert.ok(Math.abs(left.width-right.width)<30,'desktop columns should be balanced')
 await vote.getByRole('button',{name:'Collapse notification'}).click();await vote.waitFor({state:'detached'})
 await page.getByRole('tab',{name:'All',exact:true}).click()
 await vote.getByRole('button',{name:'Challenge activated',exact:true}).click()
 await vote.locator('.tlg-notification-detail-actions').getByRole('button',{name:'Open Voting Challenge',exact:true}).click()
 await page.locator('dialog[open].tlg-vote-dialog').waitFor()
 assert.equal(new URL(page.url()).pathname,'/game/overview')
 await page.waitForURL(base+'/game/overview')
 await page.locator('dialog[open]').getByRole('button',{name:'Close',exact:true}).click()
 await page.locator('dialog[open]').waitFor({state:'detached'})
 await page.getByRole('link',{name:'Return to notifications'}).click()
 await page.getByRole('tab',{name:'National Team & Club',exact:true}).click()
 const election=page.locator('.tlg-notification-item').filter({hasText:'National captain election is open'})
 await election.getByRole('button',{name:'National captain election is open',exact:true}).click()
 await election.getByText('Test Association',{exact:true}).waitFor()
 await election.getByText('Season 1 · Day 14',{exact:true}).waitFor()
 await election.getByRole('button',{name:'Open election',exact:true}).click()
 await page.waitForURL(base+'/game/national-team?tab=elections')
 await page.getByRole('link',{name:'Return to notifications'}).click()
 const tournament=page.locator('.tlg-notification-item').filter({hasText:'Main Draw accepted'})
 await tournament.locator('.tlg-notification-title-button').click()
 await tournament.locator('.tlg-notification-detail-actions').getByRole('button',{name:'Open preparation',exact:true}).waitFor()
 await tournament.getByRole('button',{name:'Open preparation',exact:true}).click()
 await page.waitForURL(base+'/game/schedule?competition=20000000-0000-4000-8000-000000000002&prepare=1')
 await page.getByRole('link',{name:'Return to notifications'}).click()
 const unknown=page.locator('.tlg-notification-item').filter({hasText:'Historical record'})
 await unknown.getByRole('button',{name:'Historical record',exact:true}).click()
 await unknown.getByText('This update no longer has an active game destination.',{exact:true}).waitFor()
 assert.equal(await unknown.locator('.tlg-notification-detail-actions button').count(),0)
 await page.setViewportSize({width:390,height:844})
 const injury=page.locator('.tlg-notification-item').filter({hasText:'Injury detected'})
 await injury.getByRole('button',{name:'Injury detected',exact:true}).click()
 const mobileLeft=await injury.locator('.tlg-notification-narrative').boundingBox(),mobileRight=await injury.locator('.tlg-notification-facts').boundingBox()
 assert.ok(mobileRight.y>=mobileLeft.y+mobileLeft.height,'mobile detail stacks')
 await injury.getByRole('button',{name:'Dismiss',exact:true}).click();await injury.waitFor({state:'detached'})
 await page.evaluate(()=>localStorage.setItem('tlg:locale','de'))
 await page.reload()
 await page.locator('.tlg-notification-item').first().locator('.tlg-notification-title-button').click()
 await page.getByRole('button',{name:'Abstimmungs-Challenge öffnen',exact:true}).waitFor()
 assert.deepEqual(errors,[])
 console.log('PASS actual notification page, read/filter behavior, desktop/mobile layout, actual voting dialog, election and preparation destinations, unsafe legacy notice, dismiss, German UI; isolated fixture only')
}finally{if(browser)await browser.close();if(server)await new Promise(r=>server.close(r));await rm(dir,{recursive:true,force:true})}
