import {readDoublesReplay} from '../../src/lib/doublesReplay.mjs';
import engine from './engine.cjs';
function verifyD05(sim,validate){
 const eq=(a,b,m)=>{if(JSON.stringify(a)!==JSON.stringify(b))throw Error(m)};
 const ids=['a','b','c','d'],players=ids.map(id=>({id,serve:60,return:60,rally:60,net:60})),teams=[players.slice(0,2),players.slice(2)];
 let points=0,negative=0;
 for(let seed=0;seed<500;seed++){
  const rules={firstServer:seed%4,noAd:seed%2===0,decidingSet:seed%3?'matchTiebreak':'fullSet',decidingReceiver:[0,1]};
  const r=sim({teams,seed,rules});
  const m={match_id:'m',match_status:'completed',team1_id:'t1',team2_id:'t2',winner_team_id:r.winnerTeam?'t2':'t1',team1_player1_id:'a',team1_player2_id:'b',team2_player1_id:'c',team2_player2_id:'d',set_scores:r.scores};
  const p={match_id:'m',version:r.version,rules,scores:r.scores,events:r.events};
  const v=validate(m,p);if(!v)throw Error('valid rejected '+seed);
  eq(v.scores,r.scores,'scores');eq(v.stats,r.stats,'player stats');for(let i=0;i<2;i++)for(const k of Object.keys(v.teamStats[i]))eq(v.teamStats[i][k],r.teamStats[i][k],'team '+k);
  eq(v.frames.length,r.events.length,'frame length');points+=v.frames.length;
  for(const [mm,pp] of [[{...m,match_status:'in_progress'},p],[{...m,match_status:'scheduled'},p],[m,{...p,match_id:'other'}],[m,{...p,events:p.events.slice(0,-1)}],[m,{...p,events:[...p.events,p.events[0]]}],[m,{...p,events:[{...p.events[0],actorId:'alien'},...p.events.slice(1)]}],[m,{...p,events:[{...p.events[0],points:[10,10]},...p.events.slice(1)]}],[m,{...p,events:[{...p.events[0],after:{games:[9,9],sets:[0,0],completedSets:0}},...p.events.slice(1)]}],[m,{...p,version:'unknown'}]]){
   eq(validate(mm,pp),null,'reject invalid');negative++;
  }
 }
 return {matches:500,frames:points,negative};
}
console.log('D05 checks PASS',verifyD05(engine.simulateDoubles,readDoublesReplay));
