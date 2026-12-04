import {readCompletedDoublesScore} from '../../src/lib/doublesCompletedScore.mjs';
import engine from './engine.cjs';
function verifyD04(read,sim){
 const eq=(a,b,m)=>{if(JSON.stringify(a)!==JSON.stringify(b))throw Error(m)};
 const assert=(v,m)=>{if(!v)throw Error(m)};
 const p=['a','b','c','d'].map(id=>({id,serve:60,return:60,rally:60,net:60}));const teams=[p.slice(0,2),p.slice(2)];
 let scored=0,tb=0,mtb=0;
 for(let seed=0;seed<500;seed++){
  const r=sim({teams,seed,rules:{decidingSet:seed%2?'matchTiebreak':'fullSet',noAd:seed%3===0}});
  const m={match_status:'completed',team1_id:'one',team2_id:'two',winner_team_id:r.winnerTeam?'two':'one',set_scores:r.scores};
  eq(read(m),r.scores,'official scores');scored++;
  if(r.scores.some(s=>s.tiebreak))tb++;if(r.scores.some(s=>s.type==='matchTiebreak'))mtb++;
  eq(read({...m,match_status:'scheduled'}),null,'no early scores');
  eq(read({...m,match_status:'in_progress'}),null,'no premature score');
  eq(read({...m,winner_team_id:r.winnerTeam?'one':'two'}),null,'winner mismatch');
 }
 const base={match_status:'completed',team1_id:'one',team2_id:'two',winner_team_id:'one',set_scores:[{type:'set',score:[6,4]},{type:'set',score:[6,2]}]};
 const bad=[{set_scores:null},{set_scores:[]},{match_status:'walkover'},{match_status:'bye'},{team2_id:null},{winner_team_id:null},{set_scores:[{type:'set',score:[6,5]},{type:'set',score:[6,2]}]},{set_scores:[{type:'set',score:[7,6]},{type:'set',score:[6,2]}]},{set_scores:[{type:'set',score:[7,6],tiebreak:[5,7]},{type:'set',score:[6,2]}]},{set_scores:[{type:'matchTiebreak',score:[10,8]},{type:'set',score:[6,2]}]},{set_scores:[...base.set_scores,{type:'set',score:[6,1]}]},{set_scores:[{type:'set',score:[6.5,4]},{type:'set',score:[6,2]}]}];
 for(const patch of bad)eq(read({...base,...patch}),null,'legacy or invalid score');
 assert(tb&&mtb,'format coverage');
 return {scored,tiebreakMatches:tb,matchTiebreakMatches:mtb,earlyOrMismatchedRejected:1500,invalidOrLegacyRejected:bad.length};
}
console.log('D04 checks PASS',verifyD04(readCompletedDoublesScore,engine.simulateDoubles));
