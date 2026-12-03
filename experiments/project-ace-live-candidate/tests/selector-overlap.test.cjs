'use strict';
const assert=require('node:assert/strict'),{spawnSync}=require('node:child_process');
const id=n=>'81000000-0000-4000-8000-'+String(n).padStart(12,'0');
const lit=x=>"'"+String(x).replaceAll("'","''")+"'";
function sql(s,role='postgres',bad=false){
 const r=spawnSync(process.env.ACE_LOCAL_PSQL,['-X','-qAt','-v','ON_ERROR_STOP=1'],{input:'SET ROLE '+role+';\n'+s+'\n',encoding:'utf8',env:process.env,maxBuffer:16*1024*1024});
 if(bad){assert.notEqual(r.status,0);return r.stderr}if(r.status!==0)throw Error(r.stderr||String(r.error));return r.stdout.trim()
}
const select=()=>JSON.parse(sql('SELECT ace_runtime_private.auto_select_tick()'));
const route=m=>JSON.parse(sql('SELECT public.prepare_tournament_match_simulation_core_v1('+lit(m)+')'));
const reservationCount=()=>Number(sql('SELECT count(*) FROM ace_runtime_private.live_selection'));
const activeCount=()=>Number(sql("SELECT count(*) FROM ace_runtime_private.live_jobs WHERE status IN ('active','settling')"));
const occupied=()=>Number(sql("SELECT count(*) FROM (SELECT match_id FROM ace_runtime_private.live_selection UNION SELECT match_id FROM ace_runtime_private.live_jobs WHERE status IN ('active','settling')) q"));
const budget=()=>Number(sql('SELECT auto_remaining FROM ace_runtime_private.live_control WHERE id'));
const clock=minute=>sql("UPDATE public.ace_auto_fixture_clock SET game_sec=20::bigint*86400+"+minute+"*60; UPDATE ace_runtime_private.live_control SET worker_seen_at=clock_timestamp()");
function main(){
 assert.equal(sql('SELECT admission_enabled FROM ace_runtime_private.live_control'),'f');
 assert.equal(select().status,'disabled_or_paused');
 assert.match(sql('SELECT ace_runtime_private.auto_select_tick()','authenticated',true),/permission denied/i);
 assert.match(sql('UPDATE ace_runtime_private.live_control SET max_active_matches=101','postgres',true),/check constraint/i);
 assert.match(sql('UPDATE ace_runtime_private.live_control SET auto_remaining=162','postgres',true),/check constraint/i);
 // Exclude the earlier B1 fixture competitions without changing selector logic.
 sql('UPDATE public.tournament_competition_entry_cycles SET field_locked_at=NULL');
 const matches=Array.from({length:161},(_,i)=>id(100+i));
 const competition=i=>id(1+Math.floor(i/24));
 for(const comp of new Set(matches.map((_,i)=>competition(i))))sql(`INSERT INTO public.tournament_world_competitions(id,tournament_edition_id,world,status) VALUES('${comp}','00000000-0000-4000-8000-000000000004','WTA','in_progress'); INSERT INTO public.tournament_draw_publications VALUES('${comp}'); INSERT INTO public.tournament_competition_entry_cycles VALUES('${comp}',now());`);
 for(let i=0;i<matches.length;i++){
  const p=id(1000+i*2),q=id(1001+i*2);
  sql(`INSERT INTO public.players(id,world,first_name,last_name,country_code,player_type,ai_profile_number,ai_starting_technical_total,ai_starting_physical_total,ai_skill_tier) VALUES('${p}','WTA','Auto','Fixture','DE','ai',${i*2+1},400,190,'standard'),('${q}','WTA','Auto','Fixture','DE','ai',${i*2+2},400,190,'standard'); INSERT INTO public.tournament_matches(id,competition_id,round_number,round_label,match_number,bracket_size,scheduled_season_week,scheduled_day,scheduled_start_minute,court_number,player1_id,player2_id,status) VALUES('${matches[i]}','${competition(i)}',1,'semifinal',${i%24+1},64,3,5,${i<96?620:770},${i%24+1},'${p}','${q}','scheduled');`);
 }
 clock(600);sql("UPDATE ace_runtime_private.live_control SET admission_enabled=true,max_active_matches=100,auto_remaining=161");
 const start=Date.now();assert.equal(select().selected,96);const firstMs=Date.now()-start;
 assert.equal(reservationCount(),96);assert.equal(occupied(),96);assert.equal(budget(),65);
 clock(620);for(const m of matches.slice(0,96))assert.equal(route(m).status,'ace_admitted');
 assert.equal(activeCount(),96);assert.equal(occupied(),96);
 clock(750);const secondStart=Date.now();assert.equal(select().selected,4);const secondMs=Date.now()-secondStart;
 assert.equal(activeCount(),96);assert.equal(occupied(),100);assert.equal(budget(),61);
 assert.equal(select().status,'capacity_reserved');assert.equal(occupied(),100);
 const chosen=JSON.parse(sql("SELECT coalesce(jsonb_agg(s.match_id ORDER BY s.match_id),'[]'::jsonb) FROM ace_runtime_private.live_selection s JOIN public.tournament_matches m ON m.id=s.match_id WHERE m.status='scheduled' AND m.scheduled_start_minute=770"));
 assert.equal(chosen.length,4);assert.deepEqual(chosen,matches.slice(96,100));
 clock(770);for(const m of chosen)assert.equal(route(m).status,'ace_admitted');
 assert.equal(activeCount(),100);assert.equal(occupied(),100);
 assert.equal(sql("SELECT count(DISTINCT capacity_slot) FROM ace_runtime_private.live_jobs WHERE status='active'"),'100');
 assert.match(sql('SELECT public.prepare_tournament_match_simulation_core_v1('+lit(matches[100])+')','postgres',true),/Fixture Legacy simulator reached/);
 assert.equal(activeCount(),100);assert.equal(budget(),61);assert.equal(select().status,'capacity_reserved');
 // The database is disposable; this test deliberately ends with 100 active jobs.
 // Do not simulate completion or reset them; the runner destroys the fixture.
 console.log(JSON.stringify({status:'PASS',first_wave_reserved:96,first_wave_active:96,second_wave_demand:65,second_wave_reserved:4,peak_occupied:100,peak_active:100,unreserved_overflow:61,legacy_route_sample:true,budget_remaining:61,first_selector_ms:firstMs,second_selector_ms:secondMs,scope:'disposable fixture; unchanged B1 selector, synthetic clock and finite budget; no settlement claim'}));
}
try{main()}catch(e){console.error(e.stack);process.exitCode=1}
