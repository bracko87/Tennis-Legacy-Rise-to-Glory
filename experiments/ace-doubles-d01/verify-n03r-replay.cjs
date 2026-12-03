'use strict';
const {spawnSync}=require('node:child_process'),assert=require('node:assert/strict'),{simulateDoubles}=require('./engine.cjs');
const id=n=>'00000000-0000-4000-8000-'+String(n).padStart(12,'0');
function sql(s,role='postgres',uid=null,denial=null){
 const p=spawnSync('psql',['-X','-qAt','-v','ON_ERROR_STOP=1'],{input:"SET ROLE "+role+"; SET request.jwt.claim.sub='"+(uid?id(uid):'')+"';\n"+s,encoding:'utf8',maxBuffer:20*1024*1024});
 if(denial){assert.notEqual(p.status,0);assert.match(p.stderr,denial);return;}
 assert.equal(p.status,0,p.stderr);return p.stdout.trim();
}
const rules={noAd:true,decidingSet:'matchTiebreak',firstServer:0,decidingReceiver:[0,0]};
const players=[1,2,3,4].map(n=>({id:id(n),serve:60,return:60,rally:60,net:60}));
const r=simulateDoubles({teams:[players.slice(0,2),players.slice(2)],seed:8,rules});
const archive=m=>({match_id:id(m),version:r.version,rules,scores:r.scores,events:r.events});
const store=(m,deny=null)=>sql("SELECT public.ace_doubles_store_candidate_v1('"+id(m)+"','"+JSON.stringify(archive(m)).replaceAll("'","''")+"'::jsonb);",'service_role',null,deny);
const view=(m,u)=>sql("SELECT public.get_completed_doubles_replay_v1('"+id(m)+"');",'authenticated',u);
const scores=(c,u)=>JSON.parse(sql("SELECT public.get_completed_doubles_scores_v1('"+id(c)+"');",'authenticated',u));
const hidden=()=>{for(const u of [11,13,15,16,17]){assert.equal(view(22,u),'');assert.deepEqual(scores(42,u),{});}};
sql("DELETE FROM public.national_team_engine_competitions;");
store(22,/no rows/i);
sql("INSERT INTO public.national_team_engine_competitions VALUES(n03_id(60),n03_id(42));");
assert.equal(JSON.parse(store(21)).status,'stored');assert.equal(JSON.parse(store(22)).status,'stored');
assert.equal(sql("SELECT national_fixture_id FROM ace_doubles_review_private.archives WHERE match_id=n03_id(22);"),id(60));
hidden();
sql("UPDATE public.n03_clock SET sec=1000000;");
for(const m of [21,22])assert.equal(JSON.parse(sql("SELECT public.ace_doubles_settle_candidate_v1('"+id(m)+"');",'service_role')).status,'completed');
assert.deepEqual(JSON.parse(view(21,15)),archive(21));
assert.deepEqual(JSON.parse(view(22,17)),archive(22));assert.equal(view(22,15),'');assert.equal(view(22,16),'');
assert.deepEqual(scores(42,17),{[id(22)]:r.scores});
sql("DELETE FROM public.national_team_engine_competitions;");
hidden();
sql("UPDATE public.tournament_doubles_matches SET schedule_reason='standard',round_label='Final' WHERE id=n03_id(22); UPDATE public.tournament_doubles_teams SET entry_source='registration' WHERE competition_id=n03_id(42); UPDATE public.tournament_series SET category_code='atp_250' WHERE id=n03_id(72); DELETE FROM public.national_team_fixture_match_slots WHERE id=n03_id(61);");
hidden();
sql("UPDATE ace_doubles_review_private.archives SET national_fixture_id=NULL WHERE match_id=n03_id(22);",'postgres',null,/immutable/i);
sql("UPDATE public.tournament_doubles_teams SET player2_id=n03_id(7) WHERE id=n03_id(31);");
assert.equal(view(21,11),'');assert.deepEqual(scores(41,11),{});
sql("UPDATE public.tournament_doubles_teams SET player2_id=n03_id(2) WHERE id=n03_id(31);");
assert.deepEqual(JSON.parse(view(21,11)),archive(21));
console.log('PASS: replay and scores fail closed on missing national links, stripped markers, participant drift, early release and unauthorized viewers');
