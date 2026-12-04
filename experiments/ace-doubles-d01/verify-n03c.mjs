import {spawnSync} from 'node:child_process';
import assert from 'node:assert/strict';
import {tickDoubles} from './doubles-worker.mjs';
const id=n=>'00000000-0000-4000-8000-'+String(n).padStart(12,'0');
const quote=v=>"'"+String(v).replaceAll("'","''")+"'";
function sql(s,role='postgres'){const p=spawnSync('psql',['-X','-qAt','-v','ON_ERROR_STOP=1'],{input:'SET ROLE '+role+';\n'+s,encoding:'utf8',maxBuffer:20*1024*1024});assert.equal(p.status,0,p.stderr);return p.stdout.trim();}
const call=(name,args=[],role='postgres')=>{const x=sql('SELECT '+name+'('+args.join(',')+');',role);return x?JSON.parse(x):null};
const snap=m=>call('ace_doubles_review_private.resolve_snapshot_v1',[quote(id(m))]);
const route=m=>call('ace_doubles_review_private.route_due_v1',[quote(id(m))]);
const conflict=(m,sec)=>sql('SELECT ace_doubles_review_private.singles_conflict_v1(n03_id('+m+'),'+sec+');');
assert.equal(snap(21),null);
sql("INSERT INTO ace_doubles_review_private.scoring_formats VALUES(n03_id(41),1,true,'matchTiebreak'),(n03_id(42),1,false,'fullSet');");
let a=snap(21),b=snap(22);assert(a&&b);assert.equal(a.surface,'clay');assert.equal(b.surface,'hard');assert.equal(a.rules.noAd,true);assert.equal(b.rules.decidingSet,'fullSet');
assert.equal(a.teams[0][0].skills.serve,41);assert.equal(a.teams[1][1].skills.fatigue,14);assert.equal(a.teams[0][0].equipment.serve_pct,5);assert.equal(a.teams[0][0].equipment.unrelated,undefined);assert.equal(a.teams[0][0].tactic.source,undefined);assert.equal(a.teams[0][0].tactic.serve,'Power serving');
for(const [change,restore] of [
 ["UPDATE auth.users SET is_anonymous=true WHERE id=n03_id(11);","UPDATE auth.users SET is_anonymous=false WHERE id=n03_id(11);"],
 ["INSERT INTO public.n03c_health VALUES(n03_id(1));","DELETE FROM public.n03c_health;"],
 ["UPDATE public.player_skills SET fatigue=101 WHERE player_id=n03_id(1);","UPDATE public.player_skills SET fatigue=11 WHERE player_id=n03_id(1);"],
 ["UPDATE public.tournament_doubles_teams SET status='withdrawn' WHERE id=n03_id(31);","UPDATE public.tournament_doubles_teams SET status='active' WHERE id=n03_id(31);"]
 ]){sql(change);assert.equal(snap(21),null);sql(restore);}
sql("UPDATE public.national_team_lineups SET revealed_at_game_second=NULL;");assert.equal(snap(22),null);sql("UPDATE public.national_team_lineups SET revealed_at_game_second=10;");
sql("INSERT INTO ace_doubles_review_private.selection VALUES(n03_id(21));UPDATE ace_doubles_review_private.control SET enabled=true;UPDATE public.tournament_matches SET status='in_progress' WHERE id=n03_id(101);");
assert.equal(route(21).status,'held_active_singles');
sql("UPDATE public.tournament_matches SET status='scheduled';");
assert.equal(route(21).status,'reserved');
assert.equal(conflict(101,10000),'t');assert.equal(conflict(102,10000),'t');assert.equal(conflict(103,10000),'f');
assert.equal(route(22).status,'held_active_doubles'); // also blocks unselected legacy route
const rpc=async(name,args)=>name==='ace_doubles_claim_candidate_v1'?call('public.'+name,[],'service_role'):call('public.'+name,[quote(args.p_match_id),quote(args.p_token),quote(JSON.stringify(args.p_archive))+'::jsonb'],'service_role');
assert.equal((await tickDoubles(rpc)).status,'stored');
sql("UPDATE public.n03_clock SET sec=1000000;");
assert.equal(call('public.ace_doubles_finish_candidate_v1',[quote(id(21))],'service_role').status,'completed');
const reveal=Number(sql("SELECT reveal_game_second FROM ace_doubles_review_private.archives WHERE match_id=n03_id(21);"));
assert.equal(conflict(101,reveal+7199),'t');assert.equal(conflict(101,reveal+7200),'f');assert.equal(conflict(102,reveal+899),'t');assert.equal(conflict(102,reveal+900),'f');
console.log('N03-C snapshot source, explicit rules, eligibility, active conflicts and recovery PASS');
