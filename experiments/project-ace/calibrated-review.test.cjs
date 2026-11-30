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
