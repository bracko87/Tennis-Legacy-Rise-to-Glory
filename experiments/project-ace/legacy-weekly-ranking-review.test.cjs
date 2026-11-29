'use strict';
const assert=require('node:assert/strict'),{rank}=require('./legacy-weekly-ranking-review.cjs');
const p=(player_id,world,seed_rating,created_at,moderation_status='approved')=>({player_id,world,seed_rating,created_at,moderation_status});
const players=[p('b','ATP',0,'2026-01-01T00:00:00Z'),p('a','ATP',0,'2026-01-01T00:00:00Z'),p('c','ATP',100,'2026-01-02T00:00:00Z'),p('retired','ATP',0,'2026-01-01T00:00:00Z','rejected'),p('w','WTA',0,'2026-01-01T00:00:00Z')];
const totals={'["ATP","retired"]':1000,'["WTA","w"]':500};
assert.deepEqual(rank(players,totals,false).map(x=>x.player_id),['c','a','b','w']);
assert.deepEqual(rank(players,totals,true).map(x=>x.player_id),['retired','c','a','b','w']);
assert.equal(rank(players,totals,false).at(-1).ranking_position,1);
console.log('PASS world separation, seed and creation/identity ordering, public versus snapshot player scope');
