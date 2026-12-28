'use strict';
const test=require('node:test');
const assert=require('node:assert/strict');
const engine=require('../worker/engine.cjs');
const V='ace-official-career-rebalance-0.9.0', OLD='ace-official-career-review-0.8.2';
const weather={environment:'indoor',temperatureC:21,windKmh:0,precipitation:'none'};
function player(x,fatigue=30){return {name:'test',serve:x,return:x,rally:x,rawServe:x,forehand:x,backhand:x,fitness:x,stamina:x,movement:x,fatigue,focus:70,confidence:70,morale:70,sharpness:85,surfaceMultiplier:1,officialScoring:{equipment:{serve:0,return:0,rally:0,net:0},missing:{racket:false,shoes:false,apparel:false},staffMultiplier:1,sourceBridgeSha256:'0'.repeat(64)},officialHealth:{weather:{environment:'indoor',precipitation:'none',heat_index:0,wind_index:0},injury:{can_compete:true,skill_modifiers:{}}}}}
function run(version,a,b,seed,surface='hard'){let s=engine.createMatch({players:[a,b],seed,surface,version,weather});for(let i=0;s.status!=='completed';i++){assert.ok(i<100);s=engine.stepGame(s);s.events=[];}assert.ok([0,1].includes(s.winner));for(const p of s.players)for(const k of ['fatigue','focus','confidence'])assert.ok(Number.isFinite(p[k])&&p[k]>=0&&p[k]<=100);return s}
test('V2 boundaries across all surfaces',()=>{let seed=0;for(const a of [0,1,50,99,100])for(const b of [0,100])for(const fatigue of [0,100])for(const surface of ['hard','clay','grass'])run(V,player(a,fatigue),player(b),++seed,surface)});
test('V2 deterministic replay',()=>{assert.deepEqual(run(V,player(55),player(50),123),run(V,player(55),player(50),123))});
test('V2 skill advantage and fatigue calibration',()=>{let wins=0,oldFat=0,newFat=0;for(let i=0;i<100;i++){const seed=(123456789+Math.imul(i,2654435761))>>>0;const flip=i%2;const a=player(55),b=player(50);const s=run(V,flip?b:a,flip?a:b,seed);wins+=s.winner===flip;newFat+=s.players[flip].fatigue;oldFat+=run(OLD,flip?b:a,flip?a:b,seed).players[flip].fatigue;}assert.ok(wins>=60,'skill advantage');assert.ok(newFat<oldFat-15*100,'fatigue reduction')});
