// Real Auth/PostgREST and exact handler on disposable Supabase; Chromium mounts actual React UI.
// By default Node hosts the handler; TVC_EDGE_RUNTIME=1 exercises the actual local Deno wrapper.
import assert from 'node:assert/strict';
import {execFileSync} from 'node:child_process';
import {createServer} from 'node:http';
import {mkdtemp,readFile,rm} from 'node:fs/promises';
import {tmpdir} from 'node:os';
import {join,resolve} from 'node:path';
import {randomUUID} from 'node:crypto';
import {createRequire} from 'node:module';
import {createClient} from '@supabase/supabase-js';
import * as esbuild from 'esbuild';
import {makeHandler} from '../supabase/functions/tennis-vote-claim/handler.mjs';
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
async function request(token,body){
 const req=new Request(origin+'/functions/v1/tennis-vote-claim',{method:'POST',headers:{Authorization:'Bearer '+token,apikey:key,'Content-Type':'application/json'},body:JSON.stringify(body)});
 const r=realEdge?await fetch(req,{redirect:'error',signal:AbortSignal.timeout(20000)}):await handler(req);
 const payload=await r.json().catch(()=>({}));
 if(r.status>=500)console.error('Local claim HTTP '+r.status+' during '+body.action+(body.provider?' / '+body.provider:''));
 return {http:r.status,...payload};
}
async function waitForRealEdge(token){
 if(!realEdge)return;
 let consecutive=0;
 for(let i=0;i<45;i++){
  try{const r=await request(token,{action:'status'});if(r.http===200&&r.status==='disabled'){if(++consecutive>=5){console.log('PASS local claim Edge worker ready (five consecutive probes)');return;}}else consecutive=0;}catch{consecutive=0}
  await new Promise(resolve=>setTimeout(resolve,2000));
 }
 throw Error('Actual local Edge Function did not stabilize on authenticated disabled status');
}
const fixtureProviders=['browsergameradar'];
const dir=await mkdtemp(join(tmpdir(),'tvc-browser-'));let browser,server;
try{
 // Each pass uses new synthetic accounts; reset the fixture-only rollout to test fail-closed behavior.
 sql("update public.tennis_vote_rollout_v1 set enabled=false; update public.tennis_vote_providers_v1 set enabled=false,self_claim_allowed=false,required=(provider='browsergameradar');");
 const a=await account(),b=await account(),consentUser=await account();
 await waitForRealEdge(a.token);
 assert.equal((await request(a.token,{action:'enroll',confirmed:true})).status,'disabled');
 assert.equal((await request('invalid',{action:'status'})).http,401);
 const guest=await client().auth.signInAnonymously();assert.ok(guest.data.session);assert.equal((await request(guest.data.session.access_token,{action:'status'})).http,403);
 assert.equal((await request(a.token,{action:'admin_status',target:b.id})).http,403);
 const denied=await a.c.rpc('tennis_vote_action_v1',{p_user:b.id,p_action:'enroll',p_confirmed:true});assert.ok(denied.error);
 sql("update public.tennis_vote_rollout_v1 set enabled=true; update public.tennis_vote_providers_v1 set enabled=true,self_claim_allowed=true,policy_evidence='CI synthetic fixture only' where required;");
 const enrollment=await request(a.token,{action:'enroll',confirmed:true});assert.equal(enrollment.enrolled,true);assert.deepEqual(enrollment.requiredProviders,fixtureProviders);assert.equal(enrollment.trackedProviders.length,7);assert.equal((await request(a.token,{action:'start',provider:'webgamecharts'})).status,'provider_disabled');
 assert.equal((await request(b.token,{action:'enroll',confirmed:true})).enrolled,true);
 const started=await request(a.token,{action:'start',provider:fixtureProviders[0]});assert.equal(started.status,'started');
 assert.equal((await request(a.token,{action:'claim',provider:fixtureProviders[0],token:started.token,confirmed:true})).status,'too_early');
 assert.equal((await request(b.token,{action:'claim',provider:fixtureProviders[0],token:started.token,confirmed:true})).status,'invalid_intent');
 console.log('PASS real JWT, guest/non-admin denial, service-only RPC, account isolation and early confirmation');
 // CI-only synthetic milestone; no provider HTTP requests.
 sql("delete from public.tennis_vote_intents_v1 where user_id='"+a.id+"';");
 sql("update public.tennis_vote_accounts_v1 set cycle=6,streak=6,pending_coins=6,last_completed=(now() at time zone 'UTC')::date-1 where user_id='"+a.id+"';");
 for(const provider of fixtureProviders.slice(0,-1)){
  const s=await request(a.token,{action:'start',provider});
  sql("update public.tennis_vote_intents_v1 set started_at=clock_timestamp()-interval '31 seconds' where token='"+s.token+"';");
  assert.equal((await request(a.token,{action:'claim',provider,token:s.token,confirmed:true})).status,'self_confirmed');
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
 // A fresh user must see and be able to activate the prominent consent button.
 const consentCtx=await browser.newContext({serviceWorkers:'block'});
 await consentCtx.route('**/*',async route=>{
  const u=new URL(route.request().url());
  if(!realEdge&&u.origin===origin&&u.pathname==='/functions/v1/tennis-vote-claim'){
   const rq=route.request(),headers=await rq.allHeaders();headers.origin=base;
   const reply=await handler(new Request(rq.url(),{method:rq.method(),headers,body:rq.postData()??undefined}));
   return route.fulfill({status:reply.status,headers:Object.fromEntries(reply.headers),body:await reply.text()});
  }
  if(u.origin===origin||u.origin===base)return route.continue();
  return route.abort();
 });
 const fresh=await consentCtx.newPage();fresh.setDefaultTimeout(45000);await fresh.goto(base);
 await fresh.getByLabel('Email',{exact:true}).fill(consentUser.email);await fresh.getByLabel('Password',{exact:true}).fill(consentUser.password);
 await fresh.getByRole('button',{name:'Sign in'}).click();await fresh.getByTestId('account').waitFor();
 await fresh.getByRole('button',{name:'Vote for us'}).click();
 const accept=fresh.getByRole('button',{name:'I accept — activate challenge'});
 await accept.waitFor();assert.ok((await accept.boundingBox()).height>=44);
 await accept.click();await fresh.getByText('Participation rules accepted · Challenge active',{exact:true}).waitFor();
 assert.equal((await request(consentUser.token,{action:'status'})).enrolled,true);
 await consentCtx.close();
 const page=await ctx.newPage();page.setDefaultTimeout(45000);
 await page.goto(base);
 await page.getByLabel('Email',{exact:true}).fill(a.email);await page.getByLabel('Password',{exact:true}).fill(a.password);
 await page.getByRole('button',{name:'Sign in'}).click();await page.getByTestId('account').waitFor();
 assert.equal(await page.getByTestId('account').innerText(),a.id);
 await page.getByRole('button',{name:'Vote for us'}).click();
 const last=page.locator('.tlg-vote-row').filter({hasText:'Browser Game Radar'});
 await page.getByText('0 / 1',{exact:true}).waitFor();
 const optional=page.locator('.tlg-vote-row').filter({hasText:'WebGameJp'});
 await optional.getByText(/Optional vote · no reward/).waitFor();
 assert.equal(await optional.locator('.tlg-vote-custom-icon svg').count(),1);
 assert.equal(await last.locator('.tlg-vote-custom-icon svg').count(),1);
 // Exercise the same live row controls for all six voluntary activities.
 for(const name of ['WebGameJp','Vote4Us','OnlineSportManagers','BrowserGamesTop','BrowserMMORPG','Arena Top100']){
  const row=page.locator('.tlg-vote-row').filter({hasText:name});
  await row.getByRole('link',{name:'Start vote'}).click();
  await row.getByRole('button',{name:/\\d+s/}).waitFor();
  // Disposable fixture advances only the server intent; no live ballots.
  // Leave the first voluntary countdown at real duration to test elapsed time.
  if(name!=='WebGameJp'){
   sql("update public.tennis_vote_intents_v1 set started_at=clock_timestamp()-interval '31 seconds' where user_id='"+a.id+"' and claimed_at is null;");
   await page.getByRole('button',{name:'Refresh',exact:true}).click();
  }
  await row.getByRole('button',{name:'Confirm completed vote'}).waitFor({timeout:45000});
  await row.getByRole('button',{name:'Confirm completed vote'}).click();
  await row.getByText('Thank you for voting!').waitFor();
  assert.equal((await request(a.token,{action:'status'})).streak,6);
  assert.equal((await request(a.token,{action:'status'})).rewardReceipts.length,0);
 }
 await page.getByText(/Activity checklist: 6 \/ 7/).waitFor();
 await page.reload();await page.getByRole('button',{name:'Vote for us'}).click();
 await optional.getByText('Thank you for voting!').waitFor();
 await last.getByRole('link',{name:'Start vote'}).click();
 await last.getByRole('button',{name:/\d+s/}).waitFor();
 // Reload must restore pending intent from real SQL, not local simulation.
 await page.reload();await page.getByRole('button',{name:'Vote for us'}).click();
 await last.getByRole('button',{name:'Confirm completed vote'}).waitFor({timeout:45000});
 await last.getByRole('button',{name:'Confirm completed vote'}).click();
 const popup=page.getByRole('alertdialog',{name:'Coins received!'});
 await popup.waitFor();await popup.getByText('+10 Coins',{exact:true}).waitFor();
 await popup.getByText('10 Coins',{exact:true}).waitFor();
 const paidReceipt=(await request(a.token,{action:'status'})).rewardReceipts[0];
 assert.equal(paidReceipt.amount,10);assert.equal(paidReceipt.balanceAfter,10);
 assert.equal((await request(b.token,{action:'reward_ack',token:paidReceipt.id})).status,'invalid_receipt');
 const ledger=sql("select count(*) from public.coin_ledger where user_id='"+a.id+"' and amount=10 and balance_after=10 and reference_id like 'tennis-vote:v1:%';");
 assert.match(ledger,/\b1\b/);
 // Recover a committed payment after browser reload without paying again.
 await page.reload();await page.getByRole('button',{name:'Vote for us'}).click();await popup.waitFor();
 await popup.getByText('+10 Coins',{exact:true}).waitFor();
 await popup.getByRole('button',{name:'OK'}).click();await popup.waitFor({state:'hidden'});
 await last.getByText('Thank you for voting!').waitFor();
 await page.getByText('Reward day completed!',{exact:true}).waitFor();
 await page.getByText('All available activities confirmed!',{exact:true}).waitFor();
 await page.getByText(/Activity checklist: 7 \/ 7/).waitFor();
 await page.locator('.tlg-vote-stats').getByText('10 Coins',{exact:true}).waitFor();
 assert.deepEqual((await request(a.token,{action:'status'})).rewardReceipts,[]);
 await page.reload();await page.getByRole('button',{name:'Vote for us'}).click();await last.getByText('Thank you for voting!').waitFor();
 assert.equal(await popup.count(),0);
 console.log('PASS committed wallet receipt popup, matching ledger, reload recovery, acknowledgment and no repeat');
 const wallet=await a.c.from('user_wallets').select('coins_balance').eq('user_id',a.id).single();assert.equal(wallet.data.coins_balance,10);
 assert.equal((await request(a.token,{action:'claim',provider:fixtureProviders.at(-1),token:randomUUID(),confirmed:true})).status,'duplicate');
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
