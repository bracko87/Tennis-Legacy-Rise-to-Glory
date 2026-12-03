'use strict';
const assert=require('node:assert/strict'),{spawnSync}=require('node:child_process'),{tick}=require('../worker/live-worker.cjs');
const id=n=>'40000000-0000-4000-8000-'+String(n).padStart(12,'0'),lit=x=>x==null?'NULL':"'"+String(x).replaceAll("'","''")+"'",json=x=>x==null?'NULL':lit(JSON.stringify(x))+'::jsonb';
function sql(s,role='postgres',bad=false){const r=spawnSync(process.env.ACE_LOCAL_PSQL,['-X','-qAt','-v','ON_ERROR_STOP=1'],{input:'SET ROLE '+role+';\n'+s+'\n',encoding:'utf8',env:process.env,maxBuffer:16*1024*1024});if(bad){assert.notEqual(r.status,0);return r.stderr}if(r.status!==0)throw Error(r.stderr||String(r.error));return r.stdout.trim()}
const select=()=>JSON.parse(sql('SELECT ace_runtime_private.auto_select_tick()'));
const selected=m=>sql('SELECT ace_runtime_private.is_selected('+lit(m)+')')==='t';
const count=()=>Number(sql('SELECT count(*) FROM ace_runtime_private.live_selection'));
const rpc=async(name,a)=>{const head=[lit(a.p_match_id),lit(a.p_token),a.p_expected_revision,lit(a.p_expected_digest)];let args=name==='ace_live_claim_v1'?'':name==='ace_live_commit_v1'?[...head,json(a.p_checkpoint),json(a.p_projection)].join(','):head.join(',');let r=sql('SELECT public.'+name+'('+args+');','service_role');return r?JSON.parse(r):null};
async function main(){
 assert.equal(sql('SELECT auto_remaining FROM ace_runtime_private.live_control'),'0');assert.equal(select().status,'disabled_or_paused');
 assert.match(sql('SELECT ace_runtime_private.auto_select_tick()','authenticated',true),/permission denied/i);
 const comp=id(1),unpublished=id(2),national=id(3),unlocked=id(4);
 for(const c of [comp,unpublished,national,unlocked])sql(`INSERT INTO public.tournament_world_competitions(id,tournament_edition_id,world,status) VALUES('${c}','00000000-0000-4000-8000-000000000004','WTA','in_progress');`);
 for(const c of [comp,national,unlocked])sql(`INSERT INTO public.tournament_draw_publications VALUES('${c}');`);
 for(const c of [comp,national,unpublished])sql(`INSERT INTO public.tournament_competition_entry_cycles VALUES('${c}',now());`);
 sql(`INSERT INTO public.tournament_competition_entry_cycles VALUES('${unlocked}',NULL);
 CREATE OR REPLACE FUNCTION public.is_national_team_engine_competition_v1(uuid) RETURNS boolean LANGUAGE sql AS $$ SELECT $1='${national}'::uuid $$;
 CREATE OR REPLACE FUNCTION public.player_tournament_blocked_by_health_v1(uuid,integer) RETURNS boolean LANGUAGE sql AS $$ SELECT $1='${id(214)}'::uuid $$;`);
 function add(i,{competition=comp,minute=620,court=i+1,week=3,p=id(200+i*2),q=id(201+i*2),human=false}={}){
  for(const [j,x] of [p,q].entries()){if(sql('SELECT count(*) FROM public.players WHERE id='+lit(x))==='0'){
   if(human&&j===0){const u=id(800+i);sql(`INSERT INTO auth.users(id,is_anonymous) VALUES('${u}',true); INSERT INTO public.players(id,world,first_name,last_name,country_code,player_type,owner_user_id) VALUES('${x}','WTA','Guest','Fixture','DE','human','${u}');`)}
   else sql(`INSERT INTO public.players(id,world,first_name,last_name,country_code,player_type,ai_profile_number,ai_starting_technical_total,ai_starting_physical_total,ai_skill_tier) VALUES('${x}','WTA','Auto','Fixture','DE','ai',${i*2+j+1},400,190,'standard');`);
  }}
  sql(`INSERT INTO public.tournament_matches(id,competition_id,round_number,round_label,match_number,bracket_size,scheduled_season_week,scheduled_day,scheduled_start_minute,court_number,player1_id,player2_id,status) VALUES('${id(100+i)}','${competition}',1,'semifinal',${i+1},64,${week},5,${minute},${court},'${p}','${q}','scheduled');`);
 }
 add(0);add(1);add(2);add(3,{competition:unpublished});add(4,{competition:national});add(5,{competition:unlocked});add(6,{human:true});add(7);add(8,{minute:600});add(9,{minute:800});add(10,{week:51});add(11,{p:id(200),court:12});add(12,{court:1});
 sql("UPDATE ace_runtime_private.live_control SET admission_enabled=true,auto_remaining=3,worker_seen_at=clock_timestamp(),max_active_matches=2");
 sql('UPDATE public.game_clock SET is_paused=true');assert.equal(select().selected,0);assert.equal(count(),0);sql('UPDATE public.game_clock SET is_paused=false');
 assert.equal(select().selected,2);assert.equal(count(),2);assert(selected(id(100)));assert(selected(id(101)));
 assert.equal(select().status,'capacity_reserved');assert.equal(count(),2);
 for(const i of [3,4,5,6,7,8,9,10,11,12])assert(!selected(id(100+i)),String(i));
 // A selected match whose field lock disappears must not route to Ace.
 sql(`UPDATE public.tournament_competition_entry_cycles SET field_locked_at=NULL WHERE competition_id='${comp}'`);
 assert(!selected(id(100)));assert(!selected(id(101)));
 assert.equal(select().removed,2);assert.equal(count(),0);
 sql(`UPDATE public.tournament_competition_entry_cycles SET field_locked_at=now() WHERE competition_id='${comp}'`);
 assert.equal(select().selected,1);assert.equal(count(),1);assert(selected(id(100)));assert.equal(select().status,'budget_exhausted');
 // Existing scheduler routes the automatic reservation, not the unselected match.
 sql('UPDATE public.ace_auto_fixture_clock SET game_sec=20::bigint*86400+620*60; UPDATE ace_runtime_private.live_control SET worker_seen_at=clock_timestamp()');
 const r=JSON.parse(sql('SELECT public.prepare_tournament_match_simulation_core_v1('+lit(id(100))+')'));assert.equal(r.status,'ace_admitted');
 assert.match(sql('SELECT public.prepare_tournament_match_simulation_core_v1('+lit(id(101))+')','postgres',true),/Fixture Legacy simulator reached/);
 let rounds=0;while(Number(sql("SELECT count(*) FROM ace_runtime_private.live_jobs WHERE status='active'"))&&rounds++<100){sql("UPDATE ace_runtime_private.live_jobs SET reveal_at=clock_timestamp()-interval '2 seconds',next_at=clock_timestamp()-interval '1 second' WHERE status='active'");await tick(rpc)}
 assert(rounds<100);assert.equal(sql("SELECT status FROM ace_runtime_private.live_jobs WHERE match_id="+lit(id(100))),'complete');assert.equal(count(),0);
 assert.equal(sql('SELECT count(*) FROM public.tournament_match_player_stats WHERE match_id='+lit(id(100))),'2');
 assert.equal(select().status,'budget_exhausted');assert.equal(count(),0);
 console.log(JSON.stringify({status:'PASS',default_inert:true,restricted_operator:true,paused_gate:true,reservation_cap:2,finite_budget:3,unpublished_unlocked_national_guest_health_excluded:true,early_late_boundary_excluded:true,eligibility_recheck:true,legacy_path_preserved:true,automatic_routing:true,official_stats:2,completed:true}));
}
main().catch(e=>{console.error(e.stack);process.exitCode=1});
