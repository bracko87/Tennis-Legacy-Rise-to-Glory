'use strict';
function readCompletedDoublesScore(match){
  if(!match||match.match_status!=='completed'||!match.team1_id||!match.team2_id||match.team1_id===match.team2_id||!Array.isArray(match.set_scores))return null;
  const winner=match.winner_team_id===match.team1_id?0:match.winner_team_id===match.team2_id?1:-1;
  if(winner<0||match.set_scores.length<2||match.set_scores.length>3)return null;
  const won=[0,0],out=[];
  const pair=v=>Array.isArray(v)&&v.length===2&&v.every(n=>Number.isSafeInteger(n)&&n>=0&&n<=20000)&&v[0]!==v[1];
  const tb=(v,target)=>pair(v)&&Math.max(...v)>=target&&Math.abs(v[0]-v[1])>=2&&(Math.max(...v)===target||Math.abs(v[0]-v[1])===2);
  for(const s of match.set_scores){
    if(won.some(n=>n===2)||!s||!pair(s.score))return null;
    const [a,b]=s.score,hi=Math.max(a,b),lo=Math.min(a,b),w=a>b?0:1;
    if(s.type==='matchTiebreak'){
      if(won[0]!==1||won[1]!==1||!tb(s.score,10)||s.tiebreak!=null)return null;
    }else if(s.type==='set'){
      if(hi===7&&lo===6){if(!tb(s.tiebreak,7)||(s.tiebreak[0]>s.tiebreak[1]?0:1)!==w)return null;}
      else if(!((hi===6&&lo<=4)||(hi===7&&lo===5))||s.tiebreak!=null)return null;
    }else return null;
    won[w]++;
    out.push({type:s.type,score:[a,b],...(s.tiebreak?{tiebreak:[...s.tiebreak]}:{})});
  }
  return won[winner]===2?out:null;
}
export {readCompletedDoublesScore};
