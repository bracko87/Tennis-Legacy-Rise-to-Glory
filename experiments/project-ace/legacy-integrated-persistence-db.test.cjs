'use strict';
const assert=require('node:assert/strict'),{open}=require('./legacy-integrated-persistence.cjs'),{connection}=require('./postgres-store.cjs'),{digest}=require('./shadow-comparison.cjs');
const {officialShape,tc,steps,state,rankingInventory,published}=require('./legacy-prematch-effects-review.test.cjs').calibratedFixture();
const id='integrated-replay-ci',db=connection(),lit=x=>"convert_from(decode('"+Buffer.from(String(x)).toString('base64')+"','base64'),'UTF8')",json=x=>lit(JSON.stringify(x))+'::jsonb';
async function main(){
 assert.throws(()=>open(id,{...process.env,ACE_INTEGRATED_REPLAY:'off'}));
 let store=open(id);assert.equal(await store.read(),null);
 const init={kind:'initialize',source:officialShape,config:tc,initial_ranking:rankingInventory};
 assert.equal((await store.advance(-1,'init',init)).revision,0);
 const req={kind:'append',step:steps[0]};
 const pair=await Promise.all([store.advance(0,'match-0',req),open(id).advance(0,'match-0',req)]);
 assert.deepEqual(pair.map(x=>x.status).sort(),['already_committed','committed']);
 assert.equal((await store.read()).payload.tournament.receipts.length,1);
 await assert.rejects(store.advance(0,'stale',{kind:'append',step:steps[1]}),e=>e.code==='ACE_REVISION_CONFLICT');
 await assert.rejects(store.advance(0,'match-0',{kind:'append',step:steps[1]}),/Conflicting/);
 // Force a failure after the checkpoint UPDATE and the new match receipt
 // INSERT: corrupt the existing result in a valid two-step append payload.
 const first=await store.read(),badAppend=structuredClone(first.payload);
 badAppend.steps.push(steps[1]);
 badAppend.tournament=require('./legacy-tournament-replay-review.cjs').replay(badAppend.source,badAppend.config,badAppend.steps);
 badAppend.tournament.results[0].prize_money_earned++;
 await assert.rejects(db.sql('SELECT ace_integrated_replay_fixture.commit_checkpoint('+[lit(id),1,lit('bad-append'),json({kind:'append',step:steps[1]}),json(badAppend)].join(',')+');'));
 assert.deepEqual(await open(id).read(),first);
 // Fresh store and a separate psql session after every committed match.
 for(let i=1;i<steps.length;i++){
  store=open(id);const cur=await store.read();assert.equal(cur.revision,i);
  assert.equal((await store.advance(i,'match-'+i,{kind:'append',step:steps[i]})).revision,i+1);
 }
 const terminal=await store.read();assert.deepEqual(terminal.payload.tournament,state);
 assert.equal(terminal.payload.config.review_engine_version,'ace-calibrated-review-0.7');
 assert.ok(terminal.payload.tournament.receipts.slice(1).every(r=>r.review_engine_version==='ace-calibrated-review-0.7'));
 assert.equal(terminal.payload.tournament.receipts[0].review_engine_version,null);
 const clock=d=>({game_second:d*86400,speed:6,paused:false});
 const p1={kind:'publish',clock:clock(374)};
 assert.equal((await open(id).advance(7,'stage',p1)).revision,8);
 const staged=await open(id).read();assert.equal(staged.payload.ranking.state.ranking.results.filter(r=>r.competition===tc.competition_id&&r.status==='pending').length,8);
 // Two different concurrent operations using one revision: exactly one wins.
 const race=await Promise.allSettled([open(id).advance(8,'monday-a',{kind:'publish',clock:clock(375)}),open(id).advance(8,'monday-b',{kind:'publish',clock:clock(375)})]);
 assert.equal(race.filter(x=>x.status==='fulfilled').length,1);assert.equal(race.filter(x=>x.status==='rejected'&&x.reason.code==='ACE_REVISION_CONFLICT').length,1);
 const done=await open(id).read();assert.equal(done.revision,9);
 assert.deepEqual(done.payload.ranking.state,published.state);
 // Database-side negative control: publication cannot mutate terminal receipts.
 const bad=structuredClone(done.payload);bad.tournament.transactions[0].amount++;
 await assert.rejects(db.sql('SELECT ace_integrated_replay_fixture.commit_checkpoint('+[lit(id),9,lit('bad'),json({kind:'publish',clock:clock(375)}),json(bad)].join(',')+');'));
 assert.deepEqual(await open(id).read(),done);
 await assert.rejects(db.sql("UPDATE ace_integrated_replay_fixture.checkpoint SET revision=99 WHERE id='integrated-replay-ci';"));
 await assert.rejects(db.sql("INSERT INTO ace_integrated_replay_fixture.prize_receipt VALUES('integrated-replay-ci','fake','{}');"));
 const retry=await store.advance(7,'stage',p1);assert.equal(retry.status,'already_committed');assert.equal(retry.revision,8);
 console.log('PASS calibrated 0.7 durable 7 match receipts, 8 results, 4 prizes, 8 new ranking contributions, fresh connections, concurrent exact retry, CAS race, rejected mutation and rollback');
}
main().catch(e=>{console.error(e);process.exitCode=1;});
