'use strict';
const assert=require('node:assert/strict'),{spawnSync}=require('node:child_process'),{tick}=require('../worker/live-worker.cjs');
const id=n=>'60000000-0000-4000-8000-'+String(n).padStart(12,'0'),lit=x=>x==null?'NULL':"'"+String(x).replaceAll("'","''")+"'",json=x=>x==null?'NULL':lit(JSON.stringify(x))+'::jsonb';
function sql(s,role='postgres',uid=null,bad=false){const r=spawnSync(process.env.ACE_LOCAL_PSQL,['-X','-qAt','-v','ON_ERROR_STOP=1'],{input:'SET ROLE '+role+';\n'+(uid?"SET request.jwt.claim.sub="+lit(uid)+";\n":"")+s+'\n',encoding:'utf8',env:process.env,maxBuffer:16*1024*1024});if(bad){assert.notEqual(r.status,0);return r.stderr}if(r.status!==0)throw Error(r.stderr||String(r.error));return r.stdout.trim()}
const parse=s=>s?JSON.parse(s):null;
const select=()=>parse(sql('SELECT ace_runtime_private.auto_select_tick()'));
const eligible=m=>sql('SELECT ace_runtime_private.auto_eligible('+lit(m)+')')==='t';
const selected=m=>sql('SELECT ace_runtime_private.is_selected('+lit(m)+')')==='t';
const rpc=async(name,a)=>{const head=[lit(a.p_match_id),lit(a.p_token),a.p_expected_revision,lit(a.p_expected_digest)];let args=name==='ace_live_claim_v1'?'':name==='ace_live_commit_v1'?[...head,json(a.p_checkpoint),json(a.p_projection)].join(','):head.join(',');return parse(sql('SELECT public.'+name+'('+args+');','service_role'))};
async function main(){
 assert.equal(sql('SELECT auto_continuous FROM ace_runtime_private.live_control'),'f');
 assert.equal(select().status,'disabled_or_paused');
 assert.match(sql('SELECT ace_runtime_private.auto_select_tick()','authenticated',null,true),/permission denied/i);
 const comp=id(1);
 sql(`INSERT INTO public.tournament_world_competitions(id,tournament_edition_id,world,status) VALUES('${comp}','00000000-0000-4000-8000-000000000004','WTA','in_progress'); INSERT INTO public.tournament_draw_publications VALUES('${comp}'); INSERT INTO public.tournament_competition_entry_cycles VALUES('${comp}',now());`);
 function human(n,owner=n,guest=false){if(sql('SELECT count(*) FROM auth.users WHERE id='+lit(id(800+owner)))==='0')sql(`INSERT INTO auth.users(id,is_anonymous) VALUES('${id(800+owner)}',${guest});`);sql(`INSERT INTO public.players(id,world,first_name,last_name,country_code,player_type,owner_user_id) VALUES('${id(n)}','WTA','Human','Fixture','DE','human','${id(800+owner)}');`)}
 function ai(n){sql(`INSERT INTO public.players(id,world,first_name,last_name,country_code,player_type,ai_profile_number,ai_starting_technical_total,ai_starting_physical_total,ai_skill_tier) VALUES('${id(n)}','WTA','Auto','Fixture','DE','ai',${n},400,190,'standard');`)}

 for(const n of [10,11,13,14,15,20,21,22,23])ai(n);
 for(const n of [12,16,17,18])human(n,n,n===18);
 function match(n,p,q,minute=650){sql(`INSERT INTO public.tournament_matches(id,competition_id,round_number,round_label,match_number,bracket_size,scheduled_season_week,scheduled_day,scheduled_start_minute,court_number,player1_id,player2_id,status) VALUES('${id(100+n)}','${comp}',1,'semifinal',${n+1},64,3,5,${minute},${n+1},'${id(p)}','${id(q)}','scheduled');`)}

 // Earlier finite-pilot fixtures are outside this time window.
 match(0,10,11,920);match(1,12,13,920);match(2,14,15,920);
 match(3,16,17,990);match(4,20,21,990);match(5,18,22,990);
 sql("UPDATE public.ace_auto_fixture_clock SET game_sec=20::bigint*86400+900*60");
 assert(eligible(id(100)));assert(!eligible(id(101)));
 // Mode is explicit and mutually exclusive with finite budgets and human-only mode.
 assert.match(sql("UPDATE ace_runtime_private.live_control SET auto_continuous=true,auto_remaining=1",'postgres',null,true),/check constraint/i);
 assert.match(sql("UPDATE ace_runtime_private.live_control SET auto_continuous=true,auto_human_pilot=true",'postgres',null,true),/check constraint/i);
 sql("UPDATE ace_runtime_private.live_control SET auto_continuous=true,auto_human_pilot=false,admission_enabled=true,worker_seen_at=clock_timestamp(),max_active_matches=2");
 for(const n of [0,1,2,3,4])assert(eligible(id(100+n)),String(n));
 assert(!eligible(id(105)));
 sql('UPDATE public.game_clock SET is_paused=true');assert.equal(select().selected,0);
 sql('UPDATE public.game_clock SET is_paused=false; UPDATE ace_runtime_private.live_control SET worker_paused=true');assert.equal(select().selected,0);
 sql('UPDATE ace_runtime_private.live_control SET worker_paused=false');
 const first=select();assert.equal(first.selected,2);assert.equal(first.continuous,true);assert.equal(first.remaining,null);
 assert(selected(id(100)));assert(selected(id(101)));assert(!selected(id(102)));
 assert.equal(select().status,'capacity_reserved');
 sql("UPDATE public.ace_auto_fixture_clock SET game_sec=20::bigint*86400+920*60; UPDATE ace_runtime_private.live_control SET worker_seen_at=clock_timestamp()");
 for(const n of [0,1])assert.equal(parse(sql('SELECT public.prepare_tournament_match_simulation_core_v1('+lit(id(100+n))+')')).status,'ace_admitted');
 assert.match(sql('SELECT public.prepare_tournament_match_simulation_core_v1('+lit(id(102))+')','postgres',null,true),/Fixture Legacy simulator reached/);
 // Advance the clock to the next reservation window while both slots are occupied.
 sql("UPDATE public.ace_auto_fixture_clock SET game_sec=20::bigint*86400+960*60");
 assert.equal(select().status,'capacity_reserved');
 async function finish(){
  let rounds=0;while(Number(sql("SELECT count(*) FROM ace_runtime_private.live_jobs WHERE status='active'"))&&rounds++<100){
   sql("UPDATE ace_runtime_private.live_jobs SET reveal_at=clock_timestamp()-interval '2 seconds',next_at=clock_timestamp()-interval '1 second' WHERE status='active'");await tick(rpc);await tick(rpc);
  }
  assert(rounds<100);assert.equal(sql("SELECT count(*) FROM ace_runtime_private.live_jobs WHERE status<>'complete'"),'0');
 }
 await finish();
 assert.equal(sql('SELECT count(*) FROM ace_runtime_private.live_selection'),'0');
 const second=select();assert.equal(second.selected,2);assert(selected(id(103)));assert(selected(id(104)));assert(!selected(id(105)));
 sql("UPDATE public.ace_auto_fixture_clock SET game_sec=20::bigint*86400+990*60; UPDATE ace_runtime_private.live_control SET worker_seen_at=clock_timestamp()");
 for(const n of [3,4])assert.equal(parse(sql('SELECT public.prepare_tournament_match_simulation_core_v1('+lit(id(100+n))+')')).status,'ace_admitted');
 await finish();
 assert.equal(sql('SELECT count(*) FROM ace_runtime_private.live_selection'),'0');
 assert.equal(sql("SELECT count(*) FROM ace_runtime_private.live_jobs WHERE match_id IN ("+[100,101,103,104].map(n=>lit(id(n))).join(',')+") AND status='complete'"),'4');
 assert.equal(sql("SELECT count(*) FROM public.tournament_match_player_stats WHERE match_id IN ("+[100,101,103,104].map(n=>lit(id(n))).join(',')+")"),'8');
 assert.equal(sql('SELECT auto_remaining FROM ace_runtime_private.live_control'),'0');
 sql("UPDATE ace_runtime_private.live_control SET admission_enabled=false");
 assert.equal(select().status,'disabled_or_paused');
 console.log(JSON.stringify({status:'PASS',default_inert:true,restricted_operator:true,exclusive_modes:true,mixed_ai_human:true,guest_excluded:true,clock_and_worker_pause:true,capacity_two:true,overflow_legacy:true,turnover:true,continuous_without_finite_budget:true,settlements:4,official_stats:8,drained_stop:true}));
}
main().catch(e=>{console.error(e.stack);process.exitCode=1});
