import assert from 'node:assert/strict';
import {spawnSync} from 'node:child_process';
import {connect,cycle} from './supervised-doubles-worker.mjs';
const id=n=>'00000000-0000-4000-8000-'+String(n).padStart(12,'0');
const quote=v=>"'"+String(v).replaceAll("'","''")+"'";
function sql(s,role='postgres',bad=null){const p=spawnSync('psql',['-X','-qAt','-v','ON_ERROR_STOP=1'],{input:'SET ROLE '+role+'; SET statement_timeout=15000;\n'+s,encoding:'utf8',maxBuffer:20*1024*1024});if(bad){assert.notEqual(p.status,0);assert.match(p.stderr,bad);return;}assert.equal(p.status,0,p.stderr);return p.stdout.trim();}
const call=(name,args=[],role='service_role')=>{const s=sql('SELECT '+name+'('+args.join(',')+');',role);return s?JSON.parse(s):null;};
const route=m=>call('ace_doubles_review_private.route_due_v1',[quote(id(m))],'postgres');
const rpc=async(name,a)=>call('public.'+name,name==='ace_doubles_commit_versioned_candidate_v1'?[quote(a.p_match_id),quote(a.p_token),quote(a.p_profile_model),quote(JSON.stringify(a.p_archive))+'::jsonb']:name==='ace_doubles_finish_candidate_v1'?[quote(a.p_match_id)]:[]);
assert.throws(()=>connect({}),/opt-in/);
assert.throws(()=>connect({ACE_DOUBLES_WORKER_OPT_IN:'yes',ACE_DOUBLES_SUPABASE_URL:'http://example.com',ACE_DOUBLES_SERVICE_ROLE_KEY:'test'}),/Invalid RPC/);
let calls=0;const api=connect({ACE_DOUBLES_WORKER_OPT_IN:'yes',ACE_DOUBLES_SUPABASE_URL:'http://127.0.0.1:1234',ACE_DOUBLES_SERVICE_ROLE_KEY:'local-test'},async(url,options)=>{calls++;assert.equal(url.pathname,'/rest/v1/rpc/ace_doubles_worker_heartbeat_candidate_v1');assert.equal(options.redirect,'error');return {ok:true,json:async()=>({paused:false,admission_enabled:false})};});
await assert.rejects(api('unapproved_rpc',{}),/allowlist/);assert.equal(calls,0);assert.equal((await api('ace_doubles_worker_heartbeat_candidate_v1')).paused,false);
sql("INSERT INTO ace_doubles_review_private.scoring_formats VALUES(n03_id(41),1,true,'matchTiebreak'),(n03_id(42),1,false,'fullSet'); INSERT INTO ace_doubles_review_private.selection VALUES(n03_id(21)),(n03_id(22)); UPDATE ace_doubles_review_private.control SET enabled=true;");
sql('SELECT public.ace_doubles_worker_heartbeat_candidate_v1();','authenticated',/permission denied/i);
assert.equal(route(21).status,'worker_unavailable');
assert.equal((await cycle(rpc)).stored,0);
assert.equal(route(21).status,'reserved');
sql('UPDATE ace_doubles_review_private.control SET worker_paused=true;');
assert.equal((await cycle(rpc)).status,'paused');assert.equal(await rpc('ace_doubles_claim_versioned_candidate_v1',{}),null);
sql('UPDATE ace_doubles_review_private.control SET enabled=false,worker_paused=false;');
assert.equal((await cycle(rpc)).stored,1);
assert.equal((await cycle(rpc)).settled,0);
sql('UPDATE public.n03_clock SET sec=1000000;');
assert.equal((await cycle(rpc)).settled,1);assert.equal((await cycle(rpc)).settled,0);
assert.equal(sql('SELECT count(*) FROM public.n03_effect_sink;'),'1');
sql("UPDATE public.n03_clock SET sec=1010800; UPDATE ace_doubles_review_private.control SET enabled=true,worker_seen_at=now()-interval '31 seconds';");
assert.equal(route(22).status,'worker_unavailable');
await cycle(rpc);assert.equal(route(22).status,'reserved');
for(let i=0;i<3;i++){assert(await rpc('ace_doubles_claim_versioned_candidate_v1',{}));sql("UPDATE ace_doubles_review_private.jobs SET lease_until=now()-interval '1 second' WHERE status='reserved';");}
assert.equal((await cycle(rpc)).quarantined,1);
assert.equal(route(22).status,'already_owned');
assert.equal(sql('SELECT count(*) FROM public.n03_legacy_calls;'),'0');
// A bad settlement must not suppress the other due item or the claim lane.
let seen=[];const mock=async(name,a)=>{seen.push([name,a]);if(name.includes('heartbeat'))return {paused:false,admission_enabled:false};if(name.includes('watchdog'))return {quarantined_total:0,quarantined_now:0};if(name.includes('due_settlement'))return [id(21),id(22)];if(name.includes('claim_versioned'))return null;if(a.p_match_id===id(21))throw Error('test failure');return {status:'completed'};};
const r=await cycle(mock);assert.equal(r.errors,1);assert.equal(r.settled,1);assert(seen.some(([n])=>n.includes('claim_versioned')));
console.log('PASS: supervised worker heartbeat, stale admission hold, pause/drain, real worker and settlement, quarantine, transport allowlist and failure isolation');
