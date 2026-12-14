// Real Auth/PostgREST and exact handler on disposable Supabase; Chromium mounts actual React UI.
// By default Node hosts the handler; TVC_EDGE_RUNTIME=1 exercises the actual local Deno wrapper.
import assert from 'node:assert/strict';
import {execFileSync} from 'node:child_process';
import {createServer} from 'node:http';
import {mkdtemp,readFile,rm} from 'node:fs/promises';
import {tmpdir} from 'node:os';
import {join,resolve} from 'node:path';
import {randomUUID,createHmac} from 'node:crypto';
import {createRequire} from 'node:module';
import {createClient} from '@supabase/supabase-js';
import * as esbuild from 'esbuild';
import {makeHandler} from '../supabase/functions/tennis-vote-claim/handler.mjs';
import {makePostbackHandler} from '../supabase/functions/tennis-vote-postback/handler.mjs';
import {DAILY_PROVIDERS} from '../src/lib/tennisVoteSites.mjs';
import {parseStatus} from './helios-local-guest-auth-acceptance.mjs';
if(process.env.GITHUB_ACTIONS!=='true')throw Error('CI only');
const sandbox=resolve('.tennis-vote-auth-sandbox');
if(!(await readFile(join(sandbox,'supabase/config.toml'),'utf8')).includes('project_id = "tennis_vote_auth_sandbox"'))throw Error('Wrong sandbox');
const raw=execFileSync('supabase',['status','-o','env'],{cwd:sandbox,encoding:'utf8',stdio:['ignore','pipe','pipe']});
const {origin,key}=parseStatus(raw);
const realEdge=process.env.TVC_EDGE_RUNTIME==='1';
const service=raw.split('\n').map(l=>l.trim()).find(l=>l.startsWith('SERVICE_ROLE_KEY='))?.slice('SERVICE_ROLE_KEY='.length).replace(/^["']|["']$/g,'');
if(!service||JSON.parse(Buffer.from(service.split('.')[1],'base64url').toString('utf8')).role!=='service_role')throw Error('Missing local service JWT');
const options={auth:{persistSession:false,autoRefreshToken:false},global:{fetch:(input,init)=>{if(new URL(typeof input==='string'?input:input.url).origin!==origin)throw Error('Nonlocal backend');return fetch(input,{...init,redirect:'error'})}}};
const admin=createClient(origin,service,options),client=()=>createClient(origin,key,options);
const sql=q=>execFileSync('docker',['exec','-i','supabase_db_tennis_vote_auth_sandbox','psql','-X','-w','-U','postgres','-d','postgres','-v','ON_ERROR_STOP=1'],{input:"DO $marker$ BEGIN IF NOT EXISTS(SELECT 1 FROM public.tennis_vote_ci_marker WHERE id) THEN RAISE EXCEPTION 'CI marker missing'; END IF; END $marker$;\n"+q,stdio:['pipe','pipe','pipe'],timeout:20000}).toString();
const handler=makeHandler({
 authenticate:async token=>{const {data,error}=await admin.auth.getUser(token);return error?null:data.user},
 call:async(name,args)=>{const {data,error}=await admin.rpc(name,args);if(error)throw error;return data},
 adminLookup:async id=>{const {data,error}=await admin.from('app_admins').select('user_id').eq('user_id',id).eq('role','admin').eq('is_active',true).maybeSingle();if(error)throw error;return !!data},
 readAdmin:async id=>{const {data,error}=await admin.from('tennis_vote_accounts_v1').select('user_id,enrolled_at,suspended,cycle,streak,pending_coins,monthly_paid,last_completed').eq('user_id',id).maybeSingle();if(error)throw error;return data},allowLocal:true});
async function account(){
 const email=randomUUID()+'@example.invalid',password='Test-'+randomUUID()+'-9';
 const r=await admin.auth.admin.createUser({email,password,email_confirm:true});if(r.error)throw Error('Local account creation failed');
 const id=r.data.user.id;assert.match(id,/^[a-f0-9-]{36}$/);
 sql("insert into public.players(owner_user_id,player_type) values('"+id+"','human'); insert into public.user_wallets(user_id) values('"+id+"');");
 const c=client(),s=await c.auth.signInWithPassword({email,password});if(s.error)throw Error('Local login failed');
 return {id,email,password,token:s.data.session.access_token,c};
}
// The local gateway may briefly return 502/504 during worker startup.
// Retry only readiness probes, never a reward mutation or callback assertion.
async function request(token,body){
 const req=new Request(origin+'/functions/v1/tennis-vote-claim',{method:'POST',headers:{Authorization:'Bearer '+token,apikey:key,'Content-Type':'application/json'},body:JSON.stringify(body)});
 const r=realEdge?await fetch(req,{redirect:'error',signal:AbortSignal.timeout(20000)}):await handler(req);
 const payload=await r.json().catch(()=>({}));
 if(r.status>=500)console.error('Local claim HTTP '+r.status+' during '+body.action+(body.provider?' / '+body.provider:''));
 return {http:r.status,...payload};
}
const arenaFixtureSecret='fixture-only-arena-ci-secret-not-live';
const radarFixtureSecret='a'.repeat(64);
const arenaHandler=makePostbackHandler({arenaSecret:arenaFixtureSecret,radarSecret:radarFixtureSecret,record:async args=>{
 const {data,error}=await admin.rpc('tennis_vote_record_verified_v1',args);if(error)throw error;return data;
}});
async function arenaReceipt(token,secret=arenaFixtureSecret){
 const req=new Request(origin+'/functions/v1/tennis-vote-postback?provider=arena_top100',{
  method:'POST',headers:{'Content-Type':'application/x-www-form-urlencoded'},
  body:new URLSearchParams({secret,voted:'1',userid:token,reset:String(Math.floor(Date.now()/1000)+43200),userip:'192.0.2.1'})
 });
 const response=realEdge?await fetch(req,{redirect:'error',signal:AbortSignal.timeout(20000)}):await arenaHandler(req);
 const payload=await response.json().catch(()=>({}));
 if(response.status>=500)console.error('Local postback HTTP '+response.status);
 return {http:response.status,...payload};
}
async function radarReceipt(token,voteId,secret=radarFixtureSecret){
 const ts=String(Math.floor(Date.now()/1000));
 const body=JSON.stringify({event:'vote',site:'browsergameradar.com',listing:'tennis-legacy-rise-to-glory',incentive:token,vote_id:voteId,voted_at:Number(ts),test:false});
 const req=new Request(origin+'/functions/v1/tennis-vote-postback?provider=browsergameradar',{method:'POST',headers:{'content-type':'application/json','x-toplist-event':'vote','x-toplist-timestamp':ts,'x-toplist-signature':'sha256='+createHmac('sha256',secret).update(ts+'.'+body).digest('hex')},body});
 const response=realEdge?await fetch(req,{redirect:'error',signal:AbortSignal.timeout(20000)}):await arenaHandler(req);
 return {http:response.status,...await response.json().catch(()=>({}))};
}
async function syntheticReceipt(provider,token){
 // Only the disposable service client can insert a receipt. No provider HTTP.
 const {data,error}=await admin.rpc('tennis_vote_record_verified_v1',{p_provider:provider,p_token:token,p_next_vote_at:null,p_external_event_id:'ci-'+randomUUID()});
 assert.ifError(error);assert.equal(data.status,'verified');
}
async function waitForRealEdge(token){
 if(!realEdge)return;
 let consecutive=0;
 for(let i=0;i<45;i++){
  try{
   const r=await request(token,{action:'status'});
   const p=await arenaReceipt(randomUUID(),'TEST');
   if(r.http===200&&r.status==='disabled'&&p.http===403&&p.status==='forbidden'){
    if(++consecutive>=5){console.log('PASS both local Edge workers ready (five consecutive probes)');return;}
   }else consecutive=0;
  }catch{consecutive=0}
  await new Promise(resolve=>setTimeout(resolve,2000));
 }
 throw Error('Actual local Edge claim and callback workers did not stabilize');
}
const dir=await mkdtemp(join(tmpdir(),'tvc-browser-'));let browser,server;
try{
 // Each pass uses new synthetic accounts; reset the fixture-only rollout to test fail-closed behavior.
 sql("update public.tennis_vote_rollout_v1 set enabled=false; update public.tennis_vote_providers_v1 set enabled=false,verification_ready=false;");
 const a=await account(),b=await account();
 await waitForRealEdge(a.token);
 assert.equal((await request(a.token,{action:'enroll',confirmed:true})).status,'disabled');
 assert.equal((await request('invalid',{action:'status'})).http,401);
 const guest=await client().auth.signInAnonymously();assert.ok(guest.data.session);assert.equal((await request(guest.data.session.access_token,{action:'status'})).http,403,'guest denial');
 assert.equal((await request(a.token,{action:'admin_status',target:b.id})).http,403,'non-admin denial');
 const denied=await a.c.rpc('tennis_vote_action_v1',{p_user:b.id,p_action:'enroll',p_confirmed:true});assert.ok(denied.error);
 sql("update public.tennis_vote_rollout_v1 set enabled=true; update public.tennis_vote_providers_v1 set enabled=true,verification_ready=true,policy_evidence='CI synthetic fixture only' where required;");
 assert.equal((await request(a.token,{action:'enroll',confirmed:true})).enrolled,true);
 assert.equal((await request(b.token,{action:'enroll',confirmed:true})).enrolled,true);
 const started=await request(a.token,{action:'start',provider:DAILY_PROVIDERS[0]});assert.equal(started.status,'started');
 assert.equal((await request(a.token,{action:'claim',provider:DAILY_PROVIDERS[0],token:started.token,confirmed:true})).status,'too_early');
 assert.equal((await request(b.token,{action:'claim',provider:DAILY_PROVIDERS[0],token:started.token,confirmed:true})).status,'invalid_intent');
 console.log('PASS real JWT, guest/non-admin denial, service-only RPC, account isolation and early confirmation');
 // CI-only synthetic milestone; no provider HTTP requests.
 sql("update public.tennis_vote_accounts_v1 set cycle=6,streak=6,pending_coins=6,last_completed=(now() at time zone 'UTC')::date-1 where user_id='"+a.id+"';");
 for(const provider of DAILY_PROVIDERS.slice(0,-1)){
  const s=await request(a.token,{action:'start',provider});
  sql("update public.tennis_vote_intents_v1 set started_at=clock_timestamp()-interval '31 seconds' where token='"+s.token+"';");
  assert.equal((await request(a.token,{action:'claim',provider,token:s.token,confirmed:true})).status,'awaiting_verification');
  if(provider==='arena_top100'){
   assert.equal((await arenaReceipt(s.token,'TEST')).http,403,'Arena TEST denial');
   assert.equal((await arenaReceipt(s.token,'incorrect-secret')).http,403,'Arena invalid secret denial');
   assert.equal((await request(a.token,{action:'claim',provider,token:s.token,confirmed:true})).status,'awaiting_verification');
   assert.deepEqual(await arenaReceipt(s.token),{http:200,status:'verified'});
   assert.deepEqual(await arenaReceipt(s.token),{http:200,status:'duplicate'});
   console.log('PASS Arena callback secret authentication, opaque receipt and duplicate rejection'+(realEdge?' through actual Deno gateway':' in Node'));
  }else await syntheticReceipt(provider,s.token);
  assert.equal((await request(a.token,{action:'claim',provider,token:s.token,confirmed:true})).status,'verified');
 }
 await esbuild.build({entryPoints:['tests/browser/tennis-vote-harness.tsx'],outfile:join(dir,'app.js'),bundle:true,format:'iife',jsx:'automatic',define:{__TL_SUPABASE_URL__:JSON.stringify(origin),__TL_SUPABASE_PUBLISHABLE_KEY__:JSON.stringify(key),__TL_VOTE_REWARDS__:'true',__TL_VOTE_PREVIEW__:'false'},loader:{'.css':'css'},logLevel:'warning'});
 const base='http://127.0.0.1:8002';
 server=createServer(async(req,res)=>{try{const p=new URL(req.url,base).pathname;if(p==='/app.js'||p==='/app.css'){res.setHeader('Content-Type',p.endsWith('.js')?'text/javascript':'text/css');res.end(await readFile(join(dir,p.slice(1))))}else{res.setHeader('Content-Type','text/html');res.end('<!doctype html><html><head><link rel="stylesheet" href="/app.css"></head><body><div id="root"></div><script src="/app.js"></script></body></html>')}}catch{res.statusCode=404;res.end()}});
 await new Promise((ok,fail)=>{server.once('error',fail);server.listen(8002,'127.0.0.1',ok)});
 const {chromium}=createRequire(import.meta.url)('/tmp/tvc-browser-tools/node_modules/playwright');
 browser=await chromium.launch({headless:true});
 const ctx=await browser.newContext({serviceWorkers:'block'});
 await ctx.route('**/*',async route=>{
  const u=new URL(route.request().url());
  if(!realEdge&&u.origin===origin&&u.pathname==='/functions/v1/tennis-vote-claim'){
   const rq=route.request(),headers=await rq.allHeaders();headers.origin=base;
   const reply=await handler(new Request(rq.url(),{method:rq.method(),headers,body:rq.postData()??undefined}));
   return route.fulfill({status:reply.status,headers:Object.fromEntries(reply.headers),body:await reply.text()});
  }
  if(u.origin===origin||u.origin===base)return route.continue();
  return route.abort();
 });
 const page=await ctx.newPage();page.setDefaultTimeout(45000);
 await page.goto(base);
 await page.getByLabel('Email',{exact:true}).fill(a.email);await page.getByLabel('Password',{exact:true}).fill(a.password);
 await page.getByRole('button',{name:'Sign in'}).click();await page.getByTestId('account').waitFor();
 assert.equal(await page.getByTestId('account').innerText(),a.id);
 await page.getByRole('button',{name:'Vote for us'}).click();
 const last=page.locator('.tlg-vote-row').filter({hasText:'Browser Game Radar'});
 await last.getByRole('link',{name:'Start vote'}).click();
 await last.getByRole('button',{name:/\d+s/}).waitFor();
 const pending=await request(a.token,{action:'status'});
 const lastIntent=pending.pendingIntents.find(i=>i.provider===DAILY_PROVIDERS.at(-1));
 assert.ok(lastIntent);assert.equal(lastIntent.verified,false);
 // Match the exact Radar outbox wire contract, with a synthetic accepted-ballot
 // receipt only. No external URL, vote or production secret is used.
 const radarVoteId=randomUUID();
 assert.equal((await radarReceipt(lastIntent.token,radarVoteId,'b'.repeat(64))).http,401);
 assert.equal((await request(a.token,{action:'status'})).pendingIntents.find(i=>i.token===lastIntent.token).verified,false);
 assert.deepEqual(await radarReceipt(lastIntent.token,radarVoteId),{http:200,status:'verified'});
 assert.deepEqual(await radarReceipt(lastIntent.token,radarVoteId),{http:200,status:'duplicate'});
 console.log('PASS signed Radar receipt, forged signature rejection and idempotent retry'+(realEdge?' through actual Deno gateway':' in Node'));
 // Reload must restore pending intent from real SQL, not local simulation.
 await page.reload();await page.getByRole('button',{name:'Vote for us'}).click();
 await last.getByRole('button',{name:'Confirm completed vote'}).waitFor({timeout:45000});
 await last.getByRole('button',{name:'Confirm completed vote'}).click();
 await last.getByText('Thank you for voting!').waitFor();
 await page.locator('.tlg-vote-stats').getByText('10 Coins',{exact:true}).waitFor();
 const wallet=await a.c.from('user_wallets').select('coins_balance').eq('user_id',a.id).single();assert.equal(wallet.data.coins_balance,10);
 assert.equal((await request(a.token,{action:'claim',provider:DAILY_PROVIDERS.at(-1),token:randomUUID(),confirmed:true})).status,'duplicate');
 console.log('PASS actual React dialog, server countdown after reload, claim, persisted confirmation and wallet refresh');
 // Admin action uses an actual registered admin identity.
 sql("insert into public.app_admins(user_id,email,role) values('"+b.id+"','"+b.email+"','admin');");
 assert.equal((await request(b.token,{action:'admin_status',target:a.id})).account.user_id,a.id);
 assert.equal((await request(b.token,{action:'admin_suspend',target:a.id,suspended:true,reason:'CI test'})).changed,true);
 assert.equal((await request(a.token,{action:'status'})).status,'suspended');
 assert.equal((await request(b.token,{action:'admin_suspend',target:a.id,suspended:false,reason:'CI restore'})).changed,true);
 console.log('PASS real JWT administrator suspension and restoration');
 console.log(realEdge?'PASS exact Deno Edge wrapper via local Supabase gateway':'PASS Node-hosted exact handler baseline');
}catch(e){console.error('FAIL TVC disposable acceptance:',String(e.message).replace(/eyJ[A-Za-z0-9._-]+/g,'[redacted]').replace(/https?:\/\/\S+/g,'[url]'));process.exitCode=1}
finally{if(browser)await browser.close();if(server)await new Promise(r=>server.close(r));await rm(dir,{recursive:true,force:true})}
