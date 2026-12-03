'use strict';
const assert=require('node:assert/strict'),{spawnSync,spawn}=require('node:child_process'),{tick}=require('../worker/live-worker.cjs'),core=require('../worker/worker-core.cjs');
const capacity=Number(process.argv[2]??5);assert([5,10,25,50,100].includes(capacity));
const baseline=({5:1,10:5,25:10,50:25,100:50})[capacity];
const paced=process.argv.includes('--paced');assert(!paced||capacity===100);
const pacedEvidence=[];
const id=n=>(({5:'10000000',10:'20000000',25:'30000000',50:'60000000',100:'70000000'})[capacity])+'-0000-4000-8000-'+String(n).padStart(12,'0');
const lit=x=>x==null?'NULL':"'"+String(x).replaceAll("'","''")+"'";
const json=x=>x==null?'NULL':lit(JSON.stringify(x))+'::jsonb';
const psqlArgs=['-X','-qAt','-v','ON_ERROR_STOP=1'];
function sql(s,role='postgres',bad=false){
 const r=spawnSync(process.env.ACE_LOCAL_PSQL,psqlArgs,{input:'SET ROLE '+role+';\n'+s+'\n',encoding:'utf8',env:process.env,maxBuffer:16*1024*1024});
 if(bad){assert.notEqual(r.status,0);return r.stderr}if(r.status!==0)throw Error(r.stderr||String(r.error));return r.stdout.trim()
}
function asyncSql(s,role='service_role'){
 return new Promise((resolve,reject)=>{
  const child=spawn(process.env.ACE_LOCAL_PSQL,psqlArgs,{env:process.env,stdio:['pipe','pipe','pipe']});
  let stdout='',stderr='';
  child.stdout.setEncoding('utf8');child.stderr.setEncoding('utf8');
  child.stdout.on('data',chunk=>{stdout+=chunk;if(stdout.length>16*1024*1024){child.kill();reject(Error('SQL response exceeds test limit'))}});
  child.stderr.on('data',chunk=>{stderr+=chunk});
  child.on('error',reject);child.stdin.on('error',reject);
  child.on('close',code=>code===0?resolve(stdout.trim()):reject(Error(stderr||'psql exited '+code)));
  child.stdin.end('SET ROLE '+role+';\n'+s+'\n');
 })
}
const parse=s=>s?JSON.parse(s):null;
const rpc=async(name,a)=>{const head=[lit(a.p_match_id),lit(a.p_token),a.p_expected_revision,lit(a.p_expected_digest)];let args=name==='ace_live_claim_v1'?'':name==='ace_live_commit_v1'?[...head,json(a.p_checkpoint),json(a.p_projection)].join(','):head.join(',');return parse(await asyncSql('SELECT public.'+name+'('+args+');'));};
const ids=Array.from({length:capacity+1},(_,i)=>id(100+i));
const comp=capacity===5?'00000000-0000-4000-8000-000000000005':id(99);
const compFor=i=>capacity<=25?comp:id(90+Math.floor(i/25));
function admit(m){return parse(sql('SELECT ace_runtime_private.admit('+lit(m)+');'))}
function count(){return Number(sql("SELECT count(*) FROM ace_runtime_private.live_jobs WHERE status IN ('active','settling')"))}
async function pacedWindow(label,seconds,expected){
 const started=Date.now();let polls=0,claims=0,peakPollMs=0,latePolls=0;
 // Same two-second polling cadence as production, but all SQL and hosted
 // transport remain inside the disposable fixture. Never alter reveal/next timestamps here.
 while(Date.now()-started<seconds*1000){
  const pollStart=Date.now();
  const last=Number(sql('SELECT coalesce(max(id),0) FROM net.fixture_requests'));
  sql('SELECT ace_runtime_private.enqueue_hosted_tick(false)');
  const tokens=parse(sql("SELECT coalesce(jsonb_agg(headers->>'x-ace-tick-ticket' ORDER BY id),'[]'::jsonb) FROM net.fixture_requests WHERE id>"+last));
  assert(tokens.length<=expected);
  await Promise.all(tokens.map(token=>tick(async(name,args)=>{
   if(name!=='ace_live_claim_v1')return rpc(name,args);
   const reply=parse(await asyncSql('SELECT public.ace_live_hosted_claim_v1('+lit(token)+');'));
   assert(reply.authorized);if(reply.job)claims++;return reply.job??null;
  })));
  assert.equal(sql('SELECT count(*) FROM ace_runtime_private.hosted_tick_tickets'),'0');
  assert.equal(count(),expected,'Unexpected loss of active matches during paced window');
  const elapsed=Date.now()-pollStart;peakPollMs=Math.max(peakPollMs,elapsed);
  if(elapsed>2000)latePolls++;polls++;
  await new Promise(resolve=>setTimeout(resolve,Math.max(0,2000-elapsed)));
 }
 const progressed=Number(sql("SELECT count(*) FROM ace_runtime_private.live_jobs WHERE status='active' AND revision>=0"));
 const advanced=Number(sql("SELECT count(*) FROM ace_runtime_private.live_jobs WHERE status='active' AND revision>=1"));
 assert.equal(progressed,expected);assert(claims>=expected);assert(peakPollMs<15000);
 if(label==='overlapping_100')assert.equal(advanced,expected);
 const evidence={label,expected,elapsed_ms:Date.now()-started,polls,claims,progressed,advanced,peak_poll_ms:peakPollMs,late_polls:latePolls,forced_reveal:false};
 pacedEvidence.push(evidence);console.log(JSON.stringify({status:'PASS',paced_window:evidence}));
}
async function main(){
 assert.equal(sql('SELECT max_active_matches FROM ace_runtime_private.live_control'),String(baseline));
 if(capacity>5)for(const competition of new Set(ids.map((_,i)=>compFor(i))))sql(`INSERT INTO public.tournament_world_competitions(id,tournament_edition_id,world,status) VALUES('${competition}','00000000-0000-4000-8000-000000000004','WTA','in_progress');`);
 assert.match(sql(`UPDATE ace_runtime_private.live_control SET max_active_matches=${capacity+1}`,'postgres',true),/check constraint/i);
 sql("UPDATE public.tournament_match_scheduling_rules SET court_count=32");
 for(let i=0;i<capacity+1;i++){
  const p=id(200+i*2),q=id(201+i*2);
  sql(`INSERT INTO public.players(id,world,first_name,last_name,country_code,player_type,ai_profile_number,ai_starting_technical_total,ai_starting_physical_total,ai_skill_tier) VALUES('${p}','WTA','Fixture','Left','DE','ai',${i*2+1},400,190,'standard'),('${q}','WTA','Fixture','Right','DE','ai',${i*2+2},400,190,'standard'); INSERT INTO public.tournament_matches(id,competition_id,round_number,round_label,match_number,bracket_size,scheduled_season_week,scheduled_day,scheduled_start_minute,court_number,player1_id,player2_id,status) VALUES('${ids[i]}','${compFor(i)}',1,'semifinal',${(capacity>25?i%25:i)+10},64,3,5,600,${(capacity>25?i%25:i)+3},'${p}','${q}','scheduled'); INSERT INTO ace_runtime_private.live_selection(match_id) VALUES('${ids[i]}');`);
 }
 sql("UPDATE ace_runtime_private.live_control SET admission_enabled=true,worker_seen_at=clock_timestamp()");
 for(const m of ids.slice(0,baseline))assert.equal(admit(m).status,'ace_admitted');
 assert.equal(admit(ids[baseline]).status,'ace_capacity_wait');assert.equal(count(),baseline);
 if(paced)await pacedWindow('first_wave_50',20,baseline);
 sql(`UPDATE ace_runtime_private.live_control SET max_active_matches=${capacity}`);
 // Race independent admission transactions against the shared scheduler lock.
 let remaining=ids.slice(baseline,capacity);
 for(let attempt=0;remaining.length&&attempt<40;attempt++){
  const result=await Promise.all(remaining.map(m=>asyncSql('SELECT ace_runtime_private.admit('+lit(m)+');','postgres').then(parse)));
  assert(result.every(x=>['ace_admitted','ace_waiting_scheduler'].includes(x.status)),JSON.stringify(result));
  remaining=remaining.filter((_,i)=>result[i].status==='ace_waiting_scheduler');
 }
 assert.equal(remaining.length,0);
 assert.equal(count(),capacity);assert.equal(admit(ids[capacity]).status,'ace_capacity_wait');
 if(paced){
  await pacedWindow('overlapping_100',60,capacity);
  assert.equal(admit(ids[capacity]).status,'ace_capacity_wait');
  // Pacing evidence is complete. Only the subsequent settlement regression is accelerated.
  sql("UPDATE ace_runtime_private.live_jobs SET reveal_at=clock_timestamp()-interval '2 seconds',next_at=clock_timestamp()-interval '1 second' WHERE status='active'");
 }
 assert.equal(sql("SELECT count(DISTINCT capacity_slot) FROM ace_runtime_private.live_jobs WHERE status='active'"),String(capacity));
 assert.match(sql("UPDATE ace_runtime_private.live_jobs SET capacity_slot=1 WHERE match_id="+lit(ids[1]),'postgres',true),/duplicate key/i);
 // Due jobs yield exactly one ticket each, without exceeding capacity.
 const before=Number(sql("SELECT count(*) FROM net.fixture_requests"));
 assert.ok(sql("SELECT ace_runtime_private.enqueue_hosted_tick(false)"));
 assert.equal(Number(sql("SELECT count(*) FROM net.fixture_requests"))-before,capacity);
 assert.equal(sql("SELECT ace_runtime_private.enqueue_hosted_tick(false)"),'');
 const tickets=parse(sql("SELECT jsonb_agg(headers->>'x-ace-tick-ticket') FROM (SELECT headers FROM net.fixture_requests ORDER BY id DESC LIMIT "+capacity+") s"));
 const claims=await Promise.all(tickets.map(t=>asyncSql("SELECT public.ace_live_hosted_claim_v1("+lit(t)+");").then(parse)));
 assert(claims.every(x=>x.authorized&&x.job));assert.equal(new Set(claims.map(x=>x.job.match_id)).size,capacity);
 assert.equal((await rpc('ace_live_claim_v1',{})),null);
 for(const t of tickets)assert.equal(parse(await asyncSql("SELECT public.ace_live_hosted_claim_v1("+lit(t)+");")).authorized,false);
 // Release the test claims; drive the actual engine with concurrent claim/commit/settle transactions.
 sql("UPDATE ace_runtime_private.live_jobs SET lease_until=clock_timestamp()-interval '1 second' WHERE status='active'");
 const seen=new Set();let rounds=0;const start=Date.now();let hostedClaims=0,peakRoundMs=0;
 // Check a paused clock freezes every active job and rejects claims, then resumes all jobs.
 if(capacity>=25){
  sql('UPDATE public.game_clock SET is_paused=true WHERE id=1');
  assert.equal(sql("SELECT count(*) FROM ace_runtime_private.live_jobs WHERE status='active' AND clock_paused_at IS NOT NULL"),String(capacity));
  assert.equal(await rpc('ace_live_claim_v1',{}),null);
  sql('UPDATE public.game_clock SET is_paused=false WHERE id=1');
  assert.equal(sql("SELECT count(*) FROM ace_runtime_private.live_jobs WHERE status='active' AND clock_paused_at IS NULL"),String(capacity));
 }
 while(count()&&rounds++<100){
  sql("UPDATE ace_runtime_private.live_jobs SET reveal_at=clock_timestamp()-interval '2 seconds',next_at=clock_timestamp()-interval '1 second' WHERE status='active'");
  const roundStart=Date.now();let results;
  if(capacity>=25){
   const last=Number(sql('SELECT coalesce(max(id),0) FROM net.fixture_requests'));
   const due=count();
   assert.ok(sql('SELECT ace_runtime_private.enqueue_hosted_tick(false)'));
   const tokens=parse(sql("SELECT jsonb_agg(headers->>'x-ace-tick-ticket' ORDER BY id) FROM net.fixture_requests WHERE id>"+last));
   assert.equal(tokens.length,due);assert(tokens.length<=capacity);
   results=await Promise.all(tokens.map(token=>tick(async(name,args)=>{
    if(name!=='ace_live_claim_v1')return rpc(name,args);
    const reply=parse(await asyncSql('SELECT public.ace_live_hosted_claim_v1('+lit(token)+');'));
    assert(reply.authorized&&reply.job);hostedClaims++;return reply.job;
   })));
   assert.equal(sql('SELECT count(*) FROM ace_runtime_private.hosted_tick_tickets'),'0');
  }else results=await Promise.all(Array.from({length:capacity},()=>tick(rpc)));
  peakRoundMs=Math.max(peakRoundMs,Date.now()-roundStart);
  for(const r of results)if(r?.match_id)seen.add(r.match_id);
 }
 assert.equal(count(),0);assert(rounds<100);if(capacity>=25)assert(hostedClaims>capacity);
 assert.equal(sql("SELECT count(*) FROM public.tournament_match_simulations WHERE match_id IN ("+ids.slice(0,capacity).map(lit).join(',')+") AND simulation_status='completed'"),String(capacity));
 assert.equal(sql("SELECT count(*) FROM public.tournament_match_player_stats WHERE match_id IN ("+ids.slice(0,capacity).map(lit).join(',')+")"),String(capacity*2));
 assert.equal(sql("SELECT count(*) FROM ace_runtime_private.live_jobs WHERE match_id IN ("+ids.slice(0,capacity).map(lit).join(',')+") AND status='complete' AND checkpoint IS NULL AND receipt IS NOT NULL"),String(capacity));
 assert.equal(sql("SELECT count(*) FROM ace_runtime_private.live_jobs j WHERE j.match_id IN ("+ids.slice(0,capacity).map(lit).join(',')+") AND (j.receipt->>'total_points')::int=(SELECT sum(total_points_won) FROM public.tournament_match_player_stats st WHERE st.match_id=j.match_id)"),String(capacity));
 assert.equal(admit(ids[capacity]).status,'ace_admitted');assert.equal(count(),1);
 for(let i=0;count()&&i<100;i++){sql("UPDATE ace_runtime_private.live_jobs SET reveal_at=clock_timestamp()-interval '2 seconds',next_at=clock_timestamp()-interval '1 second' WHERE status='active'");await tick(rpc)}
 assert.equal(count(),0);assert.equal(sql('SELECT count(*) FROM ace_runtime_private.live_selection'),'0');
 sql('UPDATE ace_runtime_private.live_control SET admission_enabled=false');
 console.log(JSON.stringify({status:'PASS',installed_capacity:baseline,peak_active:capacity,overflow_blocked:true,unique_slots:true,parallel_admission:true,single_use_claims:capacity,concurrent_settlements:capacity,official_stats:capacity*2,stat_points_parity:true,capacity_reused:true,drained:true,rounds,hostedClaims,peakRoundMs,pauseResumeAll:capacity>=25,paced_windows:pacedEvidence,accelerated_elapsed_ms:Date.now()-start,scope:'disposable PostgreSQL, actual engine, simulated HTTP transport and accelerated reveal'}));
}
main().catch(e=>{console.error(e.stack);process.exitCode=1});
