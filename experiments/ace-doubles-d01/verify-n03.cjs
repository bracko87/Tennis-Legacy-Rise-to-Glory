'use strict';
const {spawnSync}=require('node:child_process'),assert=require('node:assert/strict'),{simulateDoubles}=require('./engine.cjs');
const id=n=>'00000000-0000-4000-8000-'+String(n).padStart(12,'0');
function sql(s,role='postgres',uid=null,denial=null){
 const input='SET ROLE '+role+'; SET request.jwt.claim.sub=\''+(uid?id(uid):'')+'\';\n'+s;
 const p=spawnSync('psql',['-X','-qAt','-v','ON_ERROR_STOP=1'],{input,encoding:'utf8',maxBuffer:20*1024*1024});
 if(denial){assert.notEqual(p.status,0);assert.match(p.stderr,denial);return;}
 assert.equal(p.status,0,p.stderr);return p.stdout.trim();
}
const rules={noAd:true,decidingSet:'matchTiebreak',firstServer:0,decidingReceiver:[0,0]};
const players=[1,2,3,4].map(n=>({id:id(n),serve:60,return:60,rally:60,net:60}));
const r=simulateDoubles({teams:[players.slice(0,2),players.slice(2)],seed:8,rules});
const archive=m=>({match_id:id(m),version:r.version,rules,scores:r.scores,events:r.events});
const store=(m,p=archive(m),role='service_role',deny=null)=>sql("SELECT public.ace_doubles_store_candidate_v1('"+id(m)+"','"+JSON.stringify(p).replaceAll("'","''")+"'::jsonb);",role,11,deny);
const settle=(m,deny=null)=>sql("SELECT public.ace_doubles_settle_candidate_v1('"+id(m)+"');",'service_role',null,deny);
const view=(m,u)=>sql("SELECT public.get_completed_doubles_replay_v1('"+id(m)+"');",'authenticated',u);
const scores=(c,u)=>JSON.parse(sql("SELECT public.get_completed_doubles_scores_v1('"+id(c)+"');",'authenticated',u));
store(21,archive(21),'authenticated',/permission denied/i);
store(21,{...archive(21),seed:8},'service_role',/private archive fields/i);
store(23,archive(23),'service_role',/not reserved/i);
for(const m of [21,22])assert.equal(JSON.parse(store(m)).status,'stored');
store(21,archive(21),'service_role',/already exists/i);
assert.equal(view(21,11),'');assert.equal(view(22,17),'');assert.deepEqual(scores(41,11),{});
settle(21,/not yet finished/i);settle(22,/not yet finished/i);
sql('UPDATE public.n03_clock SET sec=1000000;');
sql("SET n03.fail='yes'; SELECT public.ace_doubles_settle_candidate_v1('"+id(22)+"');",'postgres',null,/synthetic trigger failure/i);
assert.equal(sql("SELECT status FROM public.tournament_doubles_matches WHERE id='"+id(22)+"';"),'in_progress');
assert.equal(sql('SELECT count(*) FROM public.n03_appearances;'),'0');
assert.equal(sql('SELECT count(*) FROM public.n03_effect_sink;'),'0');
for(const m of [21,22]){assert.equal(JSON.parse(settle(m)).status,'completed');assert.equal(JSON.parse(settle(m)).status,'already_settled');}
assert.deepEqual(JSON.parse(view(21,11)),archive(21));
assert.deepEqual(JSON.parse(view(22,17)),archive(22));
assert.deepEqual(JSON.parse(view(22,13)),archive(22));
assert.equal(view(22,15),'');assert.equal(view(21,16),'');assert.equal(view(23,11),'');
assert.deepEqual(scores(41,11),{[id(21)]:r.scores});assert.deepEqual(scores(42,15),{});
assert.equal(sql('SELECT count(*) FROM public.n03_appearances;'),'4');
assert.equal(sql('SELECT count(*) FROM public.n03_injuries;'),'4');
assert.equal(sql('SELECT count(*) FROM public.n03_effect_sink;'),'2');
assert.equal(sql('SELECT home_match_wins||\':\'||away_match_wins FROM public.national_team_fixtures;'),r.winnerTeam===0?'1:0':'0:1');
sql('SELECT * FROM ace_doubles_review_private.archives;','authenticated',11,/permission denied/i);
console.log('N03 archive, rollback, replay access and national trigger checks PASS');
