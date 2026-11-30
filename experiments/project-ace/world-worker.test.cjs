'use strict';
const assert=require('node:assert/strict'),fs=require('node:fs'),os=require('node:os'),path=require('node:path');
const w=require('./world-worker.cjs'),demo=require('./world-demo.cjs'),{demo:drawArgs}=require('./tournament-http.cjs'),c=require('./world-clock.cjs'),{open}=require('./tournament-store.cjs');
const p={id:'a',verified:true,isAdmin:true},q={id:'b',verified:true,synthetic:true},policy={enabled:true,adminId:'a',syntheticId:'b',multiplayerTest:true};
const args=drawArgs({pace:'fast',delaySeconds:5,mode:'manual',peerMode:'manual'},0,33,null,true);
let s=demo.create(args,p,policy,0);
const raw=(ms,game,speed)=>({server_now:new Date(ms).toISOString(),game_total_seconds:game,speed_multiplier:speed});
const at=(day,hour=10)=>c.slot(1,1,day,hour*60);
const tick=(ms,game,speed=60)=>{s=w.tick(s,raw(ms,game,speed),p,policy);};
tick(5000,at(1),0);assert.equal(s.admissions.length,0);
tick(5001,at(1),60);assert.equal(s.admissions.length,2);
tick(1000000,at(1)+3600,0);assert.equal(s.completed.length,2);assert.equal(s.draw.matches.length,3);assert.equal(s.admissions.length,2);
assert.equal(s.ledger.results.length,2);
tick(1100000,at(2));assert.equal(s.admissions.length,3);
tick(2100000,at(2)+3600);assert.equal(s.completed.length,3);assert.equal(s.draw.matches.length,5);
tick(2200000,at(3));assert.equal(s.admissions.length,5);
const mine=s.draw.scheduler.jobs.find(j=>j.playerKeys.includes('p0')&&j.status==='live');
const peer=s.draw.scheduler.jobs.find(j=>j.playerKeys.includes('p2')&&j.status==='live');
assert.ok(mine&&peer);assert.throws(()=>w.matchView(s,mine.id,p,policy,2200001),/Fresh world clock/);assert.throws(()=>w.command(s,mine.id,p,policy,2200001,'coach',2,{serve:'Power serving'}),/Fresh world clock/);assert.equal(w.matchView(s,mine.id,p,policy,2200000).managed,true);assert.equal(w.matchView(s,peer.id,q,policy,2200000).managed,true);
s=w.command(s,mine.id,p,policy,2200000,'coach',2,{serve:'Power serving'});
assert.equal(w.matchView(s,mine.id,p,policy,2200000).ownPending.serve,'Power serving');
assert.throws(()=>w.command(s,mine.id,q,policy,2200000,'coach',2,{serve:'Power serving'}),/Not your match/);
const dir=fs.mkdtempSync(path.join(os.tmpdir(),'ace-world-'));let disk;
try{disk=open(dir,s,{kind:'world'});disk.close();disk=open(dir,null,{kind:'world'});assert.deepEqual(disk.read(),s);s=disk.read();disk.close();}finally{disk?.close();fs.rmSync(dir,{recursive:true,force:true});}
tick(3200000,at(3)+3600);assert.equal(s.completed.length,5);
assert.ok(s.draw.worldSupport.events.some(x=>x.playerId==='p0'&&x.wear.some(y=>y.type==='low')));
tick(3300000,at(4));assert.equal(s.admissions.length,6);
tick(4300000,at(4)+3600);assert.equal(s.draw.phase,'completed');assert.equal(s.ledger.results.length,7);assert.equal(s.ledger.transactions.length,2);
const own=w.summary(s,p,policy,4300000),other=w.summary(s,q,policy,4300000);
assert.equal(own.champion,other.champion);assert.ok(own.career.transactions.every(x=>x.player==='p0'));assert.ok(other.career.transactions.every(x=>x.player==='p2'));assert.equal(own.career.points,0);assert.equal(other.career.support,null);
const old=JSON.stringify(s.ledger),events=JSON.stringify(s.draw.worldSupport.events);tick(4300001,at(4)+3600);assert.equal(JSON.stringify(s.ledger),old);assert.equal(JSON.stringify(s.draw.worldSupport.events),events);
tick(4400000,c.slot(1,2,1,600));assert.equal(w.summary(s,p,policy,4400000).career.points,s.ledger.results.find(x=>x.player==='p0').points);
assert.throws(()=>w.tick(s,raw(4400001,at(1),60),p,policy),/rollback/);
const blocked=demo.create(args,p,policy,0);blocked.draw.worldSupport.players.p0.injuries=[{status:'active',tournamentReturnDay:10,fullRecoveryDay:12}];
let b=w.tick(blocked,raw(5000,at(1),60),p,policy);b=w.tick(b,raw(1000000,at(1)+3600,60),p,policy);b=w.tick(b,raw(1100000,at(2),60),p,policy);b=w.tick(b,raw(2100000,at(2)+3600,60),p,policy);b=w.tick(b,raw(2200000,at(3),60),p,policy);
assert.equal(b.gates.find(x=>x.id==='draw-4').status,'blocked_injury');assert.equal(b.draw.scheduler.jobs.find(x=>x.id==='draw-4').status,'scheduled');
console.log('PASS unified calendar-gated draw, multiplayer ownership, private settlement, career support, persistence, ranking publication and injury admission hold');

 // Personal acceptance regression: five receipts, already-published
 // semifinal payout, final blocked beyond the original week.
 const lateVersion='ace-calibrated-review-0.7';
 let late=demo.create({...args,engineVersion:lateVersion},p,policy,0);
 delete late.config.syntheticScheduleRecovery; // simulate old persisted world
 const lateTick=(ms,game)=>{late=w.tick(late,raw(ms,game,60),p,policy);};
 lateTick(5000,at(1));lateTick(1000000,at(1)+3600);
 lateTick(1100000,at(2));lateTick(2100000,at(2)+3600);
 lateTick(2200000,at(3));lateTick(3200000,at(3)+3600);
 assert.equal(late.draw.scheduler.receipts.length,5);
 const lateDay=c.slot(1,2,4,235); // absolute day 12, 03:55
 lateTick(3300000,lateDay);
 assert.equal(late.gates.find(x=>x.id==='draw-6').status,'blocked');
 const receipts=structuredClone(late.draw.scheduler.receipts),ledger=structuredClone(late.ledger),support=structuredClone(late.draw.worldSupport.events);
 assert.ok(ledger.results.some(x=>x.player==='p0'&&x.status==='published'));
 const prior=late;late=demo.enableScheduleRecovery(late);
 assert.deepEqual(late.ledger,prior.ledger);assert.deepEqual(late.draw,prior.draw);
 assert.equal(demo.enableScheduleRecovery(late),late);
 assert.throws(()=>demo.enableScheduleRecovery({...late,config:{...late.config,competition:'other'}}));
 lateTick(3300001,lateDay);
 assert.equal(late.gates.find(x=>x.id==='draw-6').status,'rescheduled');
 assert.equal(late.config.lastWeek,1);
 const finalSlot=late.config.slots.find(x=>x.id==='draw-6');
 assert.equal(finalSlot.week,2);assert.ok(finalSlot.lastWeek<=5);
 const due=c.slot(1,finalSlot.week,finalSlot.day,finalSlot.minute);
 lateTick(3400000,due);
 assert.equal(late.gates.find(x=>x.id==='draw-6').status,'ready');
 lateTick(4400000,due+3600);
 assert.equal(late.draw.phase,'completed');assert.equal(late.draw.scheduler.receipts.length,6);
 assert.deepEqual(late.draw.scheduler.receipts.slice(0,5),receipts);
 assert.deepEqual(late.draw.worldSupport.events.filter(x=>x.matchId!=='draw-6'),support);
 for(const row of ledger.results)assert.deepEqual(late.ledger.results.find(x=>x.player===row.player),row);
 for(const tx of ledger.transactions)assert.deepEqual(late.ledger.transactions.find(x=>x.key===tx.key),tx);
 assert.equal(late.ledger.results.length,7);assert.equal(new Set(late.ledger.transactions.map(x=>x.key)).size,late.ledger.transactions.length);
 const settled=structuredClone(late.ledger);lateTick(4400001,due+3600);assert.deepEqual(late.ledger,settled);
 // Normal worlds and expired recovery caps must fail closed.
 let capped=demo.enableScheduleRecovery(prior);
 capped=w.tick(capped,raw(3300001,c.slot(1,6,1,600),60),p,policy);
 assert.equal(capped.gates.find(x=>x.id==='draw-6').status,'blocked');
 assert.equal(capped.draw.scheduler.receipts.length,5);
 console.log('PASS late synthetic final recovery, strict normal phase, bounded recovery, original receipts, prior ranking and prize preservation, idempotent closure');
