import {readCompletedDoublesScore} from './doublesCompletedScore.mjs';
function validateReplay(match,payload,readScore){
  if(!match||match.match_status!=='completed'||!payload||payload.match_id!==match.match_id||payload.version!=='d03-prototype-1')return null;
  const ids=[match.team1_player1_id,match.team1_player2_id,match.team2_player1_id,match.team2_player2_id];
  if(ids.some(id=>typeof id!=='string'||!id)||new Set(ids).size!==4)return null;
  const side=id=>Math.floor(ids.indexOf(id)/2);
  const score=readScore({...match,set_scores:payload.scores});
  if(!score)return null;
  if(match.set_scores!=null&&JSON.stringify(readScore(match))!==JSON.stringify(score))return null;
  const rules=payload.rules;
  if(!rules||typeof rules.noAd!=='boolean'||!['matchTiebreak','fullSet'].includes(rules.decidingSet)||!Number.isInteger(rules.firstServer)||rules.firstServer<0||rules.firstServer>3||!Array.isArray(rules.decidingReceiver)||rules.decidingReceiver.length!==2||rules.decidingReceiver.some(x=>x!==0&&x!==1))return null;
  if(!Array.isArray(payload.events)||!payload.events.length||payload.events.length>20000)return null;
  const eq=(a,b)=>Array.isArray(a)&&a.length===b.length&&a.every((v,i)=>v===b[i]);
  let cursor=rules.firstServer,sets=[0,0],games=[0,0],points=[0,0],completed=[],frames=[],events=[];
  const order=[ids[0],ids[2],ids[1],ids[3]];
  const fields=['servicePoints','servicePointsWon','returnPoints','returnPointsWon','firstServesIn','firstServePointsWon','secondServePoints','secondServePointsWon','aces','doubleFaults','winners','rallyWinners','forcedErrors','unforcedErrors','netPoints','netPointsWon','breakPointsFaced','breakPointsSaved','breakPointsOpportunities','breakPointsConverted','serviceGames','serviceGamesHeld'];
  const stats=ids.map(playerId=>({playerId,...Object.fromEntries(fields.map(k=>[k,0]))}));
  const teamPoints=[0,0];
  const add=(id,key)=>stats[ids.indexOf(id)][key]++;
  for(let i=0;i<payload.events.length;i++){
    const e=payload.events[i];
    if(!e||sets.includes(2)||e.index!==i+1||e.set!==completed.length+1||!eq(e.games,games)||!eq(e.sets,sets))return null;
    const phase=sets[0]===1&&sets[1]===1&&rules.decidingSet==='matchTiebreak'?'matchTiebreak':games[0]===6&&games[1]===6?'setTiebreak':'game';
    const n=points[0]+points[1],offset=phase==='game'||n===0?0:Math.floor((n+1)/2);
    const server=order[(cursor+offset)%4],st=side(server),rt=1-st;
    const dec=phase==='game'&&rules.noAd&&points[0]===3&&points[1]===3;
    const receiver=ids[rt*2+(dec?rules.decidingReceiver[rt]:n%2)];
    const bp=phase==='game'&&(dec||(points[rt]>=3&&points[rt]>points[st]));
    const w=e.winnerTeam;
    if(e.phase!==phase||e.serverId!==server||e.receiverId!==receiver||e.breakPoint!==bp||(w!==0&&w!==1)||!ids.includes(e.actorId)||typeof e.firstIn!=='boolean'||e.serveNumber!==(e.firstIn?1:2))return null;
    if(!['ace','doubleFault','winner','forcedError','unforcedError'].includes(e.outcome)||!Array.isArray(e.netPlayers)||e.netPlayers.length>2||e.netPlayers.some(id=>!ids.includes(id))||new Set(e.netPlayers.map(side)).size!==e.netPlayers.length)return null;
    if(e.outcome==='ace'||e.outcome==='doubleFault'){
      if(e.actorId!==server||e.netPlayers.length|| (e.outcome==='ace'?w!==st:w!==rt||e.firstIn))return null;
    }else if(side(e.actorId)!==(e.outcome==='winner'?w:1-w))return null;
    points[w]++;if(!eq(e.points,points))return null;
    teamPoints[w]++;add(server,'servicePoints');add(receiver,'returnPoints');add(w===st?server:receiver,w===st?'servicePointsWon':'returnPointsWon');
    if(e.firstIn){add(server,'firstServesIn');if(w===st)add(server,'firstServePointsWon');}else{add(server,'secondServePoints');if(w===st)add(server,'secondServePointsWon');}
    add(e.actorId,{ace:'aces',doubleFault:'doubleFaults',winner:'rallyWinners',forcedError:'forcedErrors',unforcedError:'unforcedErrors'}[e.outcome]);
    if(e.outcome==='ace'||e.outcome==='winner')add(e.actorId,'winners');
    for(const id of e.netPlayers){add(id,'netPoints');if(side(id)===w)add(id,'netPointsWon');}
    if(bp){add(server,'breakPointsFaced');add(receiver,'breakPointsOpportunities');add(w===st?server:receiver,w===st?'breakPointsSaved':'breakPointsConverted');}
    const end=phase==='game'?points[w]>=4&&(dec||points[w]-points[1-w]>=2):points[w]>=(phase==='matchTiebreak'?10:7)&&points[w]-points[1-w]>=2;
    let setEnded=false;
    if(end){
      cursor=(cursor+1)%4;
      if(phase==='matchTiebreak'){sets[w]++;completed.push({type:'matchTiebreak',score:[...points]});setEnded=true;}
      else {games[w]++;if(phase==='game'){add(server,'serviceGames');if(w===st)add(server,'serviceGamesHeld');}
      if(phase==='setTiebreak'){sets[w]++;completed.push({type:'set',score:[...games],tiebreak:[...points]});setEnded=true;}
      else if(games[w]>=6&&games[w]-games[1-w]>=2){sets[w]++;completed.push({type:'set',score:[...games]});setEnded=true;}}
    }
    if(!e.after||!eq(e.after.games,games)||!eq(e.after.sets,sets)||e.after.completedSets!==completed.length)return null;
    frames.push({set:e.set,phase,games:[...games],sets:[...sets],points:end&&phase==='game'?[0,0]:[...points],completedSets:completed.length,gameEnded:end,setEnded});
    events.push({serverId:server,receiverId:receiver,actorId:e.actorId,outcome:e.outcome,winnerTeam:w,serveNumber:e.serveNumber,breakPoint:bp});
    if(end)points=[0,0];
    if(setEnded)games=[0,0];
  }
  if(!sets.includes(2)||JSON.stringify(completed)!==JSON.stringify(score))return null;
  const teamStats=[0,1].map(t=>({team:t,pointsWon:teamPoints[t],...Object.fromEntries(fields.map(k=>[k,stats[t*2][k]+stats[t*2+1][k]]))}));
  return {scores:score,events,frames,stats,teamStats};
}
export const readDoublesReplay=(match,payload)=>validateReplay(match,payload,readCompletedDoublesScore);
