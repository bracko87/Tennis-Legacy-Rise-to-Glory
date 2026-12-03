'use strict';
const assert=require('node:assert/strict'),{spawnSync}=require('node:child_process'),{tick}=require('../worker/live-worker.cjs');
const id=n=>'50000000-0000-4000-8000-'+String(n).padStart(12,'0'),lit=x=>x==null?'NULL':"'"+String(x).replaceAll("'","''")+"'",json=x=>x==null?'NULL':lit(JSON.stringify(x))+'::jsonb';
function sql(s,role='postgres',uid=null,bad=false){const r=spawnSync(process.env.ACE_LOCAL_PSQL,['-X','-qAt','-v','ON_ERROR_STOP=1'],{input:'SET ROLE '+role+';\n'+(uid?"SET request.jwt.claim.sub="+lit(uid)+";\n":"")+s+'\n',encoding:'utf8',env:process.env,maxBuffer:16*1024*1024});if(bad){assert.notEqual(r.status,0);return r.stderr}if(r.status!==0)throw Error(r.stderr||String(r.error));return r.stdout.trim()}
const parse=s=>s?JSON.parse(s):null;
const select=()=>parse(sql('SELECT ace_runtime_private.auto_select_tick()'));
const eligible=m=>sql('SELECT ace_runtime_private.auto_eligible('+lit(m)+')')==='t';
const selected=m=>sql('SELECT ace_runtime_private.is_selected('+lit(m)+')')==='t';
const rpc=async(name,a)=>{const head=[lit(a.p_match_id),lit(a.p_token),a.p_expected_revision,lit(a.p_expected_digest)];let args=name==='ace_live_claim_v1'?'':name==='ace_live_commit_v1'?[...head,json(a.p_checkpoint),json(a.p_projection)].join(','):head.join(',');return parse(sql('SELECT public.'+name+'('+args+');','service_role'))};
async function main(){
 assert.equal(sql('SELECT auto_human_pilot FROM ace_runtime_private.live_control'),'f');assert.equal(select().status,'disabled_or_paused');
 const comp=id(1);
 sql(`INSERT INTO public.tournament_world_competitions(id,tournament_edition_id,world,status) VALUES('${comp}','00000000-0000-4000-8000-000000000004','WTA','in_progress'); INSERT INTO public.tournament_draw_publications VALUES('${comp}'); INSERT INTO public.tournament_competition_entry_cycles VALUES('${comp}',now());`);
 function human(n,owner=n,guest=false){if(sql('SELECT count(*) FROM auth.users WHERE id='+lit(id(800+owner)))==='0')sql(`INSERT INTO auth.users(id,is_anonymous) VALUES('${id(800+owner)}',${guest});`);sql(`INSERT INTO public.players(id,world,first_name,last_name,country_code,player_type,owner_user_id) VALUES('${id(n)}','WTA','Human','Fixture','DE','human','${id(800+owner)}');`)}
 function ai(n){sql(`INSERT INTO public.players(id,world,first_name,last_name,country_code,player_type,ai_profile_number,ai_starting_technical_total,ai_starting_physical_total,ai_skill_tier) VALUES('${id(n)}','WTA','Auto','Fixture','DE','ai',${n},400,190,'standard');`)}
 for(const n of [10,12,13,16,17,18,19,21,23])human(n,n,n===16);
 human(22,21);for(const n of [11,14,15,20,24,25,26])ai(n);
 // Non-anonymous but still unconverted trial is ineligible; converted trial is eligible.
 sql(`INSERT INTO control_center_private.tennis_guest_trials_v1(user_id,expires_at) VALUES('${id(817)}',now()+interval '1 day'),('${id(818)}',now()-interval '1 day'); INSERT INTO control_center_private.tennis_guest_trials_v1(user_id,expires_at,converted_at) VALUES('${id(819)}',now()+interval '1 day',now());`);
 function match(n,p,q,minute=650){sql(`INSERT INTO public.tournament_matches(id,competition_id,round_number,round_label,match_number,bracket_size,scheduled_season_week,scheduled_day,scheduled_start_minute,court_number,player1_id,player2_id,status) VALUES('${id(100+n)}','${comp}',1,'semifinal',${n+1},64,3,5,${minute},${n+1},'${id(p)}','${id(q)}','scheduled');`)}
 match(0,10,11);match(1,12,13);match(2,14,15);match(3,16,20);match(4,17,24);match(5,18,25);match(6,19,26);match(7,21,22);
 assert(eligible(id(102)));for(const n of [0,1,3,4,5,6,7])assert(!eligible(id(100+n)),String(n));
 sql("UPDATE ace_runtime_private.live_control SET auto_human_pilot=true,auto_remaining=2,admission_enabled=true,worker_seen_at=clock_timestamp(),max_active_matches=2");
 for(const n of [0,1,6])assert(eligible(id(100+n)),String(n));
 for(const n of [2,3,4,5,7])assert(!eligible(id(100+n)),String(n));
 assert.equal(select().selected,2);assert(selected(id(100)));assert(selected(id(101)));assert(!selected(id(106)));assert.equal(select().status,'budget_exhausted');
 sql("UPDATE public.ace_auto_fixture_clock SET game_sec=20::bigint*86400+650*60; UPDATE ace_runtime_private.live_control SET worker_seen_at=clock_timestamp()");
 for(const n of [0,1])assert.equal(parse(sql('SELECT public.prepare_tournament_match_simulation_core_v1('+lit(id(100+n))+')')).status,'ace_admitted');
 for(let i=0;i<2;i++)await tick(rpc);
 const get=(m,owner)=>parse(sql('SELECT public.ace_live_get_v1('+lit(id(m))+')','authenticated',id(800+owner)));
 assert.equal(get(100,10).own_side,0);assert.equal(get(100,12).own_side,null);assert.equal(get(101,12).own_side,0);assert.equal(get(101,13).own_side,1);
 function coach(m,p,owner,patch,bad=false){return sql('SELECT public.ace_live_coach_v1('+lit(id(m))+','+lit(id(p))+',0,'+json(patch)+')','authenticated',id(800+owner),bad)}
 assert.match(coach(101,13,12,{risk:'Safe'},true),/Not player owner/);
 assert.equal(parse(coach(101,12,12,{risk:'Safe'})).side,0);assert.equal(parse(coach(101,13,13,{risk:'Aggressive'})).side,1);
 let rounds=0;while(Number(sql("SELECT count(*) FROM ace_runtime_private.live_jobs WHERE status='active'"))&&rounds++<100){sql("UPDATE ace_runtime_private.live_jobs SET reveal_at=clock_timestamp()-interval '2 seconds',next_at=clock_timestamp()-interval '1 second' WHERE status='active'");await tick(rpc);await tick(rpc)}
 assert(rounds<100);assert.equal(sql("SELECT count(*) FROM ace_runtime_private.live_jobs WHERE match_id IN ("+lit(id(100))+","+lit(id(101))+") AND status='complete'"),'2');
 assert.equal(sql('SELECT count(*) FROM public.tournament_match_player_stats WHERE match_id IN ('+lit(id(100))+','+lit(id(101))+')'),'4');
 assert.equal(sql('SELECT count(*) FROM ace_runtime_private.live_selection'),'0');assert.equal(select().status,'budget_exhausted');
 console.log(JSON.stringify({status:'PASS',default_ai_only:true,human_vs_ai:true,human_vs_human:true,guest_and_unconverted_excluded:true,converted_eligible:true,same_owner_excluded:true,finite_budget:true,coaching_two_owners:true,cross_owner_denial:true,official_stats:4,settlements:2}));
}
main().catch(e=>{console.error(e.stack);process.exitCode=1});
