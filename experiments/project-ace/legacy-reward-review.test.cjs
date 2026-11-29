'use strict';
const assert=require('node:assert/strict'),{stageFor}=require('./legacy-reward-review.cjs');
for(const [size,round,stage,label] of [[128,1,'round_128','round of 128'],[64,1,'round_64','round of 64'],[32,1,'round_32','round of 32'],[16,1,'round_16','round of 16'],[8,1,'quarterfinal','quarterfinal'],[8,2,'semifinal','semifinal'],[8,3,'runner_up','final']])assert.deepEqual(stageFor(size,round),{stage,label});
assert.throws(()=>stageFor(7,1));assert.throws(()=>stageFor(8,4));
console.log('PASS Legacy finishing stage topology');
