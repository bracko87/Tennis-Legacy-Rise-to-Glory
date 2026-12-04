import assert from 'node:assert/strict';
import baseline from './profile.cjs';
import candidate from './balance-review.cjs';
import {readDoublesReplay} from '../../src/lib/doublesReplay.mjs';
const keys=['serve','return_skill','volley','forehand','backhand','movement','stamina','focus','smash'];
const player=(id,q)=>({id,skills:{...Object.fromEntries(keys.map(k=>[k,q])),fatigue:0}});
const setup=(a=65,b=65,c=65,d=65)=>({surface:'hard',teams:[[player('a',a),player('b',b)],[player('c',c),player('d',d)]]});
const scenarios={equal:setup(),plus5:setup(70,70),plus10:setup(75,75),plus20:setup(85,85),mixed:setup(85,45),fatigue40:setup(),equipment4:setup(),clay:setup(),grass:setup(),fullSet:setup()};
scenarios.fatigue40.teams[0].forEach(p=>p.skills.fatigue=40);
scenarios.equipment4.teams[0].forEach(p=>p.equipment={serve_pct:4,return_pct:4,rally_pct:4,net_pct:4});
scenarios.clay.surface='clay';scenarios.grass.surface='grass';
const N=600,results={};let validated=0;
for(const [model,sim] of Object.entries({baseline:baseline.simulateProfileDoubles,moderated:candidate.simulateModeratedDoubles})){
 const out={};
 for(const [name,input] of Object.entries(scenarios)){
  let wins=0,points=0,servicePoints=0,serviceWon=0,holds=0,games=0,first=0,aces=0,df=0;
  for(let seed=0;seed<N;seed++){
   const rules={firstServer:seed%4,noAd:name!=='fullSet',decidingSet:name==='fullSet'?'fullSet':'matchTiebreak',decidingReceiver:[0,1]};
   const r=sim({...input,seed,rules});
   const m={match_id:'m',match_status:'completed',team1_id:'t1',team2_id:'t2',winner_team_id:r.winnerTeam?'t2':'t1',team1_player1_id:'a',team1_player2_id:'b',team2_player1_id:'c',team2_player2_id:'d',set_scores:r.scores};
   const p={match_id:'m',version:r.version,rules,scores:r.scores,events:r.events};
   const verified=readDoublesReplay(m,p);assert(verified,model+' '+name+' invalid replay');validated++;
   assert.deepEqual(verified.stats,r.stats);assert.equal(r.events.length,r.teamPoints[0]+r.teamPoints[1]);
   wins+=r.winnerTeam===0;points+=r.events.length;
   for(const t of r.teamStats){servicePoints+=t.servicePoints;serviceWon+=t.servicePointsWon;holds+=t.serviceGamesHeld;games+=t.serviceGames;first+=t.firstServesIn;aces+=t.aces;df+=t.doubleFaults;}
  }
  out[name]={win:wins/N,points:points/N,service:serviceWon/servicePoints,hold:holds/games,first:first/servicePoints,aces:aces/servicePoints,doubleFaults:df/servicePoints};
 }
 results[model]=out;
}
const a=results.baseline,b=results.moderated;
for(const r of [a,b]){assert(r.equal.win>=.44&&r.equal.win<=.56);assert(r.plus5.win>r.equal.win&&r.plus10.win>r.plus5.win&&r.plus20.win>r.plus10.win);assert(r.fatigue40.win<r.equal.win);assert(r.equipment4.win>r.equal.win);assert(r.fullSet.points>r.equal.points);assert(r.mixed.win>=.40&&r.mixed.win<=.60);}
assert(b.plus5.win<a.plus5.win&&b.plus10.win<a.plus10.win&&b.plus20.win<a.plus20.win);
assert(b.fatigue40.win>a.fatigue40.win&&b.fatigue40.win<b.equal.win);
assert.deepEqual(a.hard??a.equal,a.clay);assert.deepEqual(a.clay,a.grass);
assert(b.clay.hold<b.equal.hold&&b.grass.hold>b.equal.hold);
const fixture={...setup(),seed:42};
assert.deepEqual(candidate.simulateModeratedDoubles(fixture),candidate.simulateModeratedDoubles(fixture));
assert.notEqual(candidate.simulateBalancedDoubles(fixture).profileModel,candidate.simulateModeratedDoubles(fixture).profileModel);
for(const value of [-1,101,NaN]){const x={...setup(),seed:42};x.teams[0][0].skills.fatigue=value;assert.throws(()=>candidate.simulateModeratedDoubles(x),/Invalid fatigue/);}
console.log(JSON.stringify({status:'PASS',matches:validated,scenarios:Object.keys(scenarios).length,seedCount:N,results},null,2));
