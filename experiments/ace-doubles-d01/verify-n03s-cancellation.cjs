'use strict';
const {spawnSync,spawn}=require('node:child_process'),assert=require('node:assert/strict');
function sql(s,role='postgres',bad=null){
 const p=spawnSync('psql',['-X','-qAt','-v','ON_ERROR_STOP=1'],{input:'SET ROLE '+role+'; SET statement_timeout=5000;\n'+s,encoding:'utf8'});
 if(bad){assert.notEqual(p.status,0);assert.match(p.stderr,bad);return;}
 assert.equal(p.status,0,p.stderr);return p.stdout.trim();
}
const retry=()=>sql("SELECT public.ace_reconcile_national_fixture_candidate_v1(public.n03s_id(40));",'service_role');
const status=(n)=>sql("SELECT status FROM public.national_team_fixture_match_slots WHERE id=public.n03s_id("+n+");");
async function main(){
 sql("SELECT public.ace_reconcile_national_fixture_candidate_v1(public.n03s_id(40));",'authenticated',/permission denied/i);
 // Hold the scheduled doubles engine row in another session. The retry must not block.
 const lock=spawn('psql',['-X','-qAt','-v','ON_ERROR_STOP=1'],{stdio:['pipe','pipe','pipe']});
 let output='',errors='';
 lock.stderr.on('data',d=>errors+=d.toString());
 const ready=new Promise((res,rej)=>{lock.stdout.on('data',d=>{output+=d.toString();if(output.includes('LOCKED'))res();});lock.on('error',rej);lock.on('exit',c=>rej(Error('Lock session exited '+c+' '+errors)));});
 lock.stdin.write("BEGIN; SELECT id FROM public.tournament_doubles_matches WHERE id=public.n03s_id(12) FOR UPDATE; SELECT 'LOCKED';\n");
 try{
  await ready;
  assert.equal(retry(),'0');assert.equal(status(4),'scheduled');assert.equal(status(5),'scheduled');
  assert.equal(sql('SELECT status FROM public.national_team_fixtures;'),'in_progress');
 }finally{
  lock.stdin.end('ROLLBACK;\\q\n');
  await new Promise(resolve=>lock.on('close',resolve));
 }
 assert.equal(retry(),'1');assert.equal(status(5),'cancelled_dead_rubber');
 assert.equal(sql('SELECT status FROM public.tournament_doubles_matches;'),'cancelled');
 assert.equal(status(4),'scheduled');assert.equal(sql('SELECT status FROM public.tournament_matches;'),'in_progress');
 assert.equal(sql('SELECT status FROM public.national_team_fixtures;'),'in_progress');
 assert.equal(sql('SELECT count(*) FROM public.national_team_division_standings;'),'0');
 // Simulate the other worker's completion boundary; no fabricated engine score is under test here.
 sql("UPDATE public.tournament_matches SET status='completed'; UPDATE public.national_team_fixture_match_slots SET status='completed',winner_association_id=public.n03s_id(51) WHERE id=public.n03s_id(4); SELECT public.finalize_national_fixture_result_v1(public.n03s_id(40));");
 assert.equal(sql("SELECT status||':'||home_match_wins||':'||away_match_wins FROM public.national_team_fixtures;"),'completed:3:1');
 assert.equal(sql('SELECT sum(standings_points) FROM public.national_team_division_standings;'),'2');
 assert.equal(sql('SELECT count(*) FROM public.n03s_events;'),'2');
 assert.equal(retry(),'0');
 sql("SELECT public.finalize_national_fixture_result_v1(public.n03s_id(40));");
 assert.equal(sql('SELECT sum(ties_played) FROM public.national_team_division_standings;'),'2');
 assert.equal(sql('SELECT count(*) FROM public.n03s_events;'),'2');
 console.log('PASS: locked engine skipped, scheduled dead rubber cancelled, active singles preserved, finalization and standings once');
}
main().catch(e=>{console.error(e.stack);process.exitCode=1;});
