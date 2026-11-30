'use strict';
const assert=require('node:assert/strict'),fs=require('node:fs'),vm=require('node:vm');
const engine=require('./engine.cjs'),{fixtureProfiles}=require('./profiles.cjs'),{freeze,simulate}=require('./shadow-comparison.cjs');
const version='ace-calibrated-review-0.7',old='ace-tactical-review-0.6';
// Independent reproduction of the actual offline experiment: run 0.6
// with its fatigue expression changed and a post-probability serving offset.
// Keep the original module cache untouched.
const src=fs.readFileSync(require.resolve('./engine.cjs'),'utf8');
const needle='(1-fatigueCoefficient*(p.fatigue/100)**1.35)';
assert.equal(src.split(needle).length,2);
const reference={exports:{}};
const tactics=require('./tactical-v3-review.cjs');
const patched={...tactics,probabilities(...args){const q=tactics.probabilities(...args);return {...q,firstIn:Math.max(.45,Math.min(.80,q.firstIn+.06))};}};
vm.runInThisContext('(function(require,module,exports){'+src.replace(needle,'(1-.06*(p.fatigue/100)**1.35)')+'\n})')((id)=>id==='./tactical-v3-review.cjs'?patched:require(id),reference,reference.exports);
const ref=reference.exports;
const normalize=s=>({...s,version:old});
let count=0;
for(const surface of ['hard','clay','grass'])for(const fatigue of [0,25,55,75])for(const seed of [17,419]){
 const players=fixtureProfiles('power','defensive',surface,false,{hands:['left','right']});
 players[0].fatigue=fatigue;players[1].fatigue=0;
 const options={players,seed,surface,bestOf:surface==='grass'?5:3};
 let a=engine.createMatch({...options,version}),b=ref.createMatch({...options,version:old});
 assert.deepEqual(normalize(a),b);
 for(const side of [0,1])for(const first of [true,false]){
  assert.deepEqual(engine.probabilities(a,side,first),ref.probabilities(b,side,first));
  const q=engine.probabilities(a,side,first);assert.ok(q.firstIn>=.45&&q.firstIn<=.80);
 }
 if(seed===419){const patch={risk:'Aggressive',servePlacement:'Wide',returnPosition:'Deeper'};a=engine.queueTactics(a,0,patch);b=ref.queueTactics(b,0,patch);}
 let games=0;while(a.status!=='completed'){assert.ok(++games<=100);a=engine.stepGame(a);b=ref.stepGame(b);assert.deepEqual(normalize(a),b);}
 count++;
}
const players=fixtureProfiles('balanced','balanced','hard',false,{});
const a=engine.createMatch({players,version:old,seed:1}),b=engine.createMatch({players,version:'ace-context-0.5',seed:1});
for(const side of [0,1])for(const first of [true,false])assert.deepEqual(engine.probabilities(a,side,first),engine.probabilities(b,side,first));
assert.equal(engine.createMatch({players}).version,'ace-poc-0.1');
const snapshot=require('./sample-legacy-snapshot.json');
const f=freeze({match_id:'synthetic-match',competition_id:'synthetic-competition',source_revision:0,snapshot,seed:71,ace_version:version});
assert.equal(simulate(f).engine_version,version);assert.deepEqual(simulate(f),simulate(f));
console.log('PASS '+count+' full-match experimental parity cases, bounded serving, active coaching, explicit version and frozen-input replay');

const {importSnapshot}=require('./legacy-snapshot.cjs'),{calculate}=require('./official-statistics.cjs'),{digest}=require('./shadow-comparison.cjs');
const patch1={approach:'Defensive',rally:'Extend rallies',serve:'Safe first serve',servePlacement:'Wide',returnGame:'Attack second serve',returnPosition:'Closer',courtPosition:'Inside baseline',target:'Movement',risk:'Balanced'};
const patch2={...patch1,approach:'Aggressive',rally:'Shorten points',serve:'Power serving',servePlacement:'T',returnGame:'Safe return',returnPosition:'Deeper',courtPosition:'Net attack',target:'Backhand',risk:'Aggressive'};
const active=freeze({...f,snapshot:{...snapshot,review_tactics:[patch1,patch2]}});
assert.notEqual(active.input_sha256,f.input_sha256);
assert.deepEqual(simulate(active),simulate(active));
assert.notEqual(simulate(active).point_trace_sha256,simulate(f).point_trace_sha256);
// Reproduce the prior private comparison method directly, independently of
// the new shadow adapter. Check the same point digest and official statistics.
const imported=importSnapshot(snapshot);
let manual=engine.createMatch({players:imported.players,surface:imported.surface,bestOf:imported.bestOf,weather:imported.weather,seed:active.seed,version});
manual=engine.queueTactics(manual,0,patch1);manual=engine.queueTactics(manual,1,patch2);
let steps=0;while(manual.status!=='completed'){assert.ok(++steps<=100);manual=engine.stepGame(manual);}
const points=manual.events.filter(x=>x.kind==='point');
assert.equal(simulate(active).point_trace_sha256,digest(points));
assert.deepEqual(simulate(active).stats,calculate(points));
assert.equal(simulate(active).winner_id,active.player_ids[manual.winner]);
const bad=structuredClone(active);bad.snapshot.review_tactics[0].risk='Safe';assert.throws(()=>simulate(bad),/Frozen input mismatch/);
for(const value of [null,[],[patch1],[patch1,{risk:'Safe'}],[patch1,{...patch2,unknown:'x'}],[patch1,{...patch2,serve:'unknown'}]]){
 assert.throws(()=>freeze({...f,snapshot:{...snapshot,review_tactics:value}}));
}
assert.throws(()=>freeze({...active,ace_version:'ace-context-0.5'}),/Invalid review tactics/);
assert.deepEqual(freeze(f),f);
console.log('PASS captured 0.7 tactics: full-match direct parity, exact digest binding, complete controls, version isolation and malformed patch rejection');
