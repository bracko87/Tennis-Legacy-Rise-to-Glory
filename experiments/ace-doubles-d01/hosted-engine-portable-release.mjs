// Pinned portable hosted worker; no credentials.
const factories={"./engine.cjs":function(require,module,exports){
'use strict';
function simulateDoubles(input) {
  'use strict';
  const fail = m => { throw new Error(m); };
  if (!input || !Array.isArray(input.teams) || input.teams.length !== 2 ||
      input.teams.some(t => !Array.isArray(t) || t.length !== 2)) fail('Exactly two teams of two required');
  const players = input.teams.flat();
  if (players.some(p => !p || typeof p.id !== 'string' || !p.id.trim()) || new Set(players.map(p => p.id)).size !== 4) fail('Four distinct player IDs required');
  for (const p of players) for (const k of ['serve','return','rally','net']) if (!Number.isFinite(p[k]) || p[k]<0 || p[k]>100) fail('Invalid skill: '+k);
  if (!Number.isInteger(input.seed) || input.seed<0 || input.seed>4294967295) fail('Invalid unsigned seed');
  const cfg = {noAd:true,decidingSet:'matchTiebreak',firstServer:0,decidingReceiver:[0,0],...input.rules};
  if (typeof cfg.noAd!=='boolean'|| !['matchTiebreak','fullSet'].includes(cfg.decidingSet) || !Number.isInteger(cfg.firstServer)||cfg.firstServer<0||cfg.firstServer>3||!Array.isArray(cfg.decidingReceiver)||cfg.decidingReceiver.length!==2||cfg.decidingReceiver.some(x=>x!==0&&x!==1)) fail('Invalid scoring rules');
  const allowed=['noAd','decidingSet','firstServer','decidingReceiver'];
  if (Object.keys(input.rules||{}).some(k=>!allowed.includes(k))) fail('Unknown rule');
  let state=input.seed>>>0;
  function rng(){state=(state+0x6D2B79F5)>>>0;let t=state;t=Math.imul(t^(t>>>15),t|1);t^=t+Math.imul(t^(t>>>7),t|61);return ((t^(t>>>14))>>>0)/4294967296;}
  const order=[0,2,1,3], team=i=>Math.floor(i/2), mate=i=>i^1;
  let next=cfg.firstServer, sets=[0,0], games=[0,0], points=[0,0], scores=[], events=[];
  function point(server,phase,decider=false){
    if(events.length>=20000) fail('Point bound exceeded; no result emitted');
    const side=team(server), other=1-side, parity=(points[0]+points[1])%2;
    const receiver=other*2+(decider?cfg.decidingReceiver[other]:parity);
    const a=players[server],b=players[receiver],c=players[mate(server)],d=players[mate(receiver)];
    const difference=.36*(a.serve-b.return)+.24*(c.net-d.net)+.20*((a.rally+c.rally-b.rally-d.rally)/2)+.20*(a.net-b.net);
    const probability=Math.max(.12,Math.min(.88,.60+difference/180));
    const breakPoint=phase==='game'&&(decider||(points[other]+1>=4&&points[other]+1-points[side]>=2));
    const detail=playPoint(players,server,receiver,probability,rng);
    const winner=detail.winnerTeam;
    points[winner]++;
    events.push({index:events.length+1,set:scores.length+1,phase,serverId:a.id,receiverId:b.id,...detail,breakPoint,points:[...points],games:[...games],sets:[...sets]});
    markTransition();
    return winner;
  }
  function markTransition(){
    const event=events[events.length-1];
    event.after={games:[...games],sets:[...sets],completedSets:scores.length};
  }
  function tiebreak(target,phase){
    points=[0,0];const first=next;
    while(true){
      const n=points[0]+points[1],offset=n===0?0:Math.floor((n+1)/2);
      const w=point(order[(first+offset)%4],phase);
      if(points[w]>=target&&points[w]-points[1-w]>=2){next=(first+1)%4;return w;}
    }
  }
  while(Math.max(...sets)<2){
    games=[0,0];points=[0,0];
    if(sets[0]===1&&sets[1]===1&&cfg.decidingSet==='matchTiebreak'){
      const w=tiebreak(10,'matchTiebreak');scores.push({type:'matchTiebreak',score:[...points]});sets[w]++;markTransition();break;
    }
    while(true){
      if(games[0]===6&&games[1]===6){
        const w=tiebreak(7,'setTiebreak');games[w]++;scores.push({type:'set',score:[...games],tiebreak:[...points]});sets[w]++;markTransition();break;
      }
      points=[0,0];const server=order[next];
      while(true){
        const decider=cfg.noAd&&points[0]===3&&points[1]===3;
        const w=point(server,'game',decider);
        if(points[w]>=4&&(decider||points[w]-points[1-w]>=2)){games[w]++;next=(next+1)%4;markTransition();break;}
      }
      const w=games[0]>games[1]?0:1;
      if(games[w]>=6&&games[w]-games[1-w]>=2){scores.push({type:'set',score:[...games]});sets[w]++;markTransition();break;}
    }
  }
  const winnerTeam=sets[0]===2?0:1;
  const statistics=aggregateStatistics(input.teams,events);
  return {version:'d03-prototype-1',mode:'precalculated',winnerTeam,setsWon:sets,scores,events,stats:statistics.players,teamStats:statistics.teams,teamPoints:statistics.teams.map(t=>t.pointsWon)};
}
function playPoint(players,server,receiver,probability,rng){
  const side=Math.floor(server/2),other=1-side,a=players[server],b=players[receiver];
  const clamp=(v,lo,hi)=>Math.max(lo,Math.min(hi,v));
  const firstIn=rng()<clamp(.60+(a.serve-50)*.002,.45,.78);
  const serveNumber=firstIn?1:2;
  const secondFault=!firstIn&&rng()<clamp(.10-(a.serve-50)*.0012,.025,.18);
  if(secondFault)return {winnerTeam:other,firstIn,serveNumber,outcome:'doubleFault',actorId:a.id,netPlayers:[]};
  const aceChance=clamp((firstIn?.075:.015)+(a.serve-b.return)*.0012,.005,.20);
  if(rng()<aceChance)return {winnerTeam:side,firstIn,serveNumber,outcome:'ace',actorId:a.id,netPlayers:[]};
  const winnerTeam=rng()<clamp(probability+(firstIn?.015:-.065),.08,.92)?side:other;
  const net=[];
  for(const t of [0,1]){
    const i=t*2,j=i+1;
    const candidate=rng()<.5?i:j;
    if(rng()<clamp(.30+players[candidate].net*.003,.25,.65))net.push(candidate);
  }
  const outcomeRoll=rng();
  const outcome=outcomeRoll<.39?'winner':outcomeRoll<.72?'forcedError':'unforcedError';
  const actorTeam=outcome==='winner'?winnerTeam:1-winnerTeam;
  const atNet=net.find(i=>Math.floor(i/2)===actorTeam);
  const actor=atNet!==undefined&&rng()<.66?atNet:actorTeam*2+(rng()<.5?0:1);
  return {winnerTeam,firstIn,serveNumber,outcome,actorId:players[actor].id,netPlayers:net.map(i=>players[i].id)};
}
function aggregateStatistics(teams,events){
  const ids=teams.flat().map(p=>p.id),side=id=>Math.floor(ids.indexOf(id)/2);
  const fields=['servicePoints','servicePointsWon','returnPoints','returnPointsWon','firstServesIn','firstServePointsWon','secondServePoints','secondServePointsWon','aces','doubleFaults','winners','rallyWinners','forcedErrors','unforcedErrors','netPoints','netPointsWon','breakPointsFaced','breakPointsSaved','breakPointsOpportunities','breakPointsConverted','serviceGames','serviceGamesHeld','returnGames','returnGamesWon'];
  const players=ids.map(playerId=>({playerId,...Object.fromEntries(fields.map(k=>[k,0]))}));
  const byId=new Map(players.map(p=>[p.playerId,p]));
  const teamStats=[0,1].map(team=>({team,...Object.fromEntries(fields.map(k=>[k,0])),pointsWon:0}));
  function add(id,key){const p=byId.get(id);if(!p)throw Error('Unknown point participant');p[key]++;teamStats[side(id)][key]++;}
  for(const e of events){
    const s=e.serverId,r=e.receiverId,w=e.winnerTeam,serverTeam=side(s);
    teamStats[w].pointsWon++;
    add(s,'servicePoints');add(r,'returnPoints');
    add(w===serverTeam?s:r,w===serverTeam?'servicePointsWon':'returnPointsWon');
    if(e.firstIn){add(s,'firstServesIn');if(w===serverTeam)add(s,'firstServePointsWon');}
    else {add(s,'secondServePoints');if(w===serverTeam)add(s,'secondServePointsWon');}
    const field={ace:'aces',doubleFault:'doubleFaults',winner:'rallyWinners',forcedError:'forcedErrors',unforcedError:'unforcedErrors'}[e.outcome];
    if(!field)throw Error('Unknown outcome');
    add(e.actorId,field);
    if(e.outcome==='ace'||e.outcome==='winner')add(e.actorId,'winners');
    for(const id of e.netPlayers){add(id,'netPoints');if(side(id)===w)add(id,'netPointsWon');}
    if(e.breakPoint){add(s,'breakPointsFaced');add(r,'breakPointsOpportunities');add(w===serverTeam?s:r,w===serverTeam?'breakPointsSaved':'breakPointsConverted');}
    if(e.phase==='game'&&e.after.games[w]===e.games[w]+1){
      add(s,'serviceGames');teamStats[1-serverTeam].returnGames++;
      // Both receiving partners share the return game; individual return-game
      // count is credited to the team only, not the last point's receiver.
      if(w===serverTeam)add(s,'serviceGamesHeld');else teamStats[w].returnGamesWon++;
    }
  }
  // Remove individual return-game fields rather than publish misleading zeroes.
  for(const p of players){delete p.returnGames;delete p.returnGamesWon;}
  return {players,teams:teamStats};
}
module.exports={simulateDoubles,aggregateStatistics};

},
"./profile.cjs":function(require,module,exports){
'use strict';
const {simulateDoubles}=require('./engine.cjs');
function profileDoubles(input,simulateDoubles){
  const fail=m=>{throw new Error(m)};
  const finite=(v,min,max,k)=>{if(!Number.isFinite(v)||v<min||v>max)fail('Invalid '+k);return v};
  const clamp=v=>Math.max(0,Math.min(100,v));
  const surfaces=['hard','clay','grass','carpet'];
  if(!input||!surfaces.includes(input.surface)||!Array.isArray(input.teams)||input.teams.length!==2||input.teams.some(t=>!Array.isArray(t)||t.length!==2))fail('Invalid profile fixture');
  const chemistry=input.chemistry??[50,50];
  if(!Array.isArray(chemistry)||chemistry.length!==2)fail('Invalid chemistry');
  chemistry.forEach(v=>finite(v,0,100,'chemistry'));
  const keys=['serve','return_skill','volley','forehand','backhand','movement','stamina','focus','smash','fatigue'];
  const eqKeys=['serve_pct','return_pct','rally_pct','net_pct','movement_pct','stamina_pct','focus_pct'];
  const tactics={
    approach:['Defensive','Balanced','Aggressive'],
    rally:['Shorten points','Balanced rallies','Extend rallies'],
    serve:['Safe first serve','Balanced','Power serving','Serve + 1'],
    returnGame:['Safe return','Balanced','Aggressive return','Attack second serve'],
    courtPosition:['Deep baseline','Normal baseline','Inside baseline','Net attack'],
    target:['Automatic','Backhand','Forehand','Movement','Stamina','Second serve'],
    risk:['Safe','Balanced','Aggressive']
  };
  const effective=input.teams.map((team,side)=>team.map(p=>{
    if(!p||!p.skills||typeof p.id!=='string')fail('Missing player profile');
    const s=p.skills;keys.forEach(k=>finite(s[k],0,100,k));
    const e=p.equipment??{};for(const k of Object.keys(e))if(!eqKeys.includes(k))fail('Unknown equipment modifier '+k);
    const mod=k=>finite(e[k]??0,-50,50,k);
    const t=p.tactic??{};
    if(Object.keys(t).some(k=>!Object.hasOwn(tactics,k)))fail('Unknown tactic field');
    for(const [k,v] of Object.entries(t))if(!tactics[k].includes(v))fail('Invalid tactic '+k);
    const quality=(...values)=>values.reduce((a,b)=>a+b,0)/values.length;
    const delta=(q,scale=.12)=>(q-50)*scale;
    const fatigue=1-.003*s.fatigue;
    const surface=finite(p.surfaceAffinity?.[input.surface]??0,-10,10,'surface affinity');
    const bond=(chemistry[side]-50)*.08;
    let serve=s.serve,ret=s.return_skill,rally=quality(s.forehand,s.backhand,s.movement,s.stamina),net=quality(s.volley,s.smash);
    if(t.serve==='Power serving')serve+=delta(s.serve);
    if(t.serve==='Serve + 1')serve+=delta(quality(s.serve,s.forehand));
    if(t.serve==='Safe first serve')serve+=delta(quality(s.serve,s.focus),.07);
    if(t.returnGame==='Aggressive return')ret+=delta(quality(s.return_skill,s.forehand));
    if(t.returnGame==='Attack second serve')ret+=delta(s.return_skill);
    if(t.returnGame==='Safe return')ret+=delta(quality(s.return_skill,s.focus),.07);
    if(t.rally==='Shorten points')rally+=delta(quality(s.serve,s.forehand,s.volley));
    if(t.rally==='Extend rallies')rally+=delta(quality(s.return_skill,s.movement,s.stamina));
    if(t.courtPosition==='Net attack')net+=delta(quality(s.volley,s.smash,s.serve));
    if(t.courtPosition==='Inside baseline')net+=delta(quality(s.volley,s.movement),.08);
    if(t.courtPosition==='Deep baseline')rally+=delta(quality(s.return_skill,s.movement,s.stamina),.08);
    if(t.approach==='Aggressive')rally+=delta(quality(s.serve,s.forehand,s.volley),.08);
    if(t.approach==='Defensive')rally+=delta(quality(s.return_skill,s.movement,s.stamina),.08);
    if(t.risk==='Aggressive')serve+=delta(quality(s.focus,s.serve,s.forehand),.08);
    if(t.risk==='Safe')ret+=delta(quality(s.focus,s.stamina,s.return_skill),.08);
    // Opponent-specific targeting requires shot-level state; deliberately not used here.
    const apply=(value,pct,bonus=0)=>clamp((value*(1+pct/100)+surface+bonus)*fatigue);
    return {id:p.id,serve:apply(serve,mod('serve_pct')+mod('focus_pct')*.1),return:apply(ret,mod('return_pct')+mod('focus_pct')*.1),rally:apply(rally,mod('rally_pct')+mod('movement_pct')*.25+mod('stamina_pct')*.25,bond),net:apply(net,mod('net_pct')+mod('movement_pct')*.15,bond)};
  }));
  const r=simulateDoubles({teams:effective,seed:input.seed,rules:input.rules});
  return {...r,profileModel:'d02-experimental-1',surface:input.surface};
}
module.exports={profileDoubles,simulateProfileDoubles:input=>profileDoubles(input,simulateDoubles)};

},
"./balance-review.cjs":function(require,module,exports){
'use strict';
// Experimental calibration only. Do not select this model in the worker without approval.
const {profileDoubles}=require('./profile.cjs');
const {simulateDoubles}=require('./engine.cjs');
const MODEL='d02-balance-review-2';
const surfaceAdjustments=Object.freeze({
 hard:{serve:0,return:0,rally:0,net:0},
 clay:{serve:-2,return:1,rally:2,net:-1},
 grass:{serve:2,return:-1,rally:-1,net:1},
 carpet:{serve:1,return:-0.5,rally:0,net:0.5}
});
const strengthScale=.72,fatigueScale=2/3;
const clamp=v=>Math.max(0,Math.min(100,v));
function simulateBalancedDoubles(input){
 // Validate the original inputs before scaling anything. The injected engine
 // sees only the effective four-player strengths from the existing profile.
 const r=profileDoubles(input,({teams,seed,rules})=>{
  const adjustment=surfaceAdjustments[input.surface];
  const effective=teams.map(t=>t.map(p=>({id:p.id,...Object.fromEntries(['serve','return','rally','net'].map(k=>[k,clamp(50+(p[k]-50)*strengthScale+adjustment[k])]))})));
  return simulateDoubles({teams:effective,seed,rules});
 });
 return {...r,profileModel:MODEL};
}
function simulateModeratedDoubles(input){
 // A separate fatigue alternative, with explicit original range checks.
 if(!input?.teams||!Array.isArray(input.teams)||input.teams.some(t=>!Array.isArray(t)||t.some(p=>!Number.isFinite(p?.skills?.fatigue)||p.skills.fatigue<0||p.skills.fatigue>100)))throw Error('Invalid fatigue');
 return {...simulateBalancedDoubles({...input,teams:input.teams.map(t=>t.map(p=>({...p,skills:{...p.skills,fatigue:p.skills.fatigue*fatigueScale}})) )}),profileModel:'d02-balance-review-2-moderated'};
}
module.exports={MODEL,simulateBalancedDoubles,simulateModeratedDoubles};

}};
const cache=Object.create(null);
function require(name){if(cache[name])return cache[name].exports;if(!Object.hasOwn(factories,name))throw Error('Unknown bundled module');const m={exports:{}};cache[name]=m;factories[name](require,m,m.exports);return m.exports;}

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
const readDoublesReplay=(match,payload)=>validateReplay(match,payload,readCompletedDoublesScore);

const models=Object.freeze({'d02-experimental-1':require('./profile.cjs').simulateProfileDoubles,'d02-balance-review-2-moderated':require('./balance-review.cjs').simulateModeratedDoubles});
const uuid=/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;
export async function tickVersionedDoubles(rpc){
 const job=await rpc('ace_doubles_claim_versioned_candidate_v1',{});
 if(!job)return {status:'idle'};
 const s=job.snapshot;
 if(!s||s.match_id!==job.match_id||!job.token||!Array.isArray(s.teams)||s.teams.length!==2||!Array.isArray(s.teamIds)||s.teamIds.length!==2)throw Error('Invalid snapshot');
 if(!Object.hasOwn(models,job.profile_model))throw Error('Unsupported reserved model');
 const result=models[job.profile_model](s);
 if(result.profileModel!==job.profile_model)throw Error('Model identity mismatch');
 const ids=s.teams.flat().map(p=>p.id);
 const archive={match_id:job.match_id,version:result.version,rules:s.rules,scores:result.scores,events:result.events};
 const m={match_id:job.match_id,match_status:'completed',team1_id:s.teamIds[0],team2_id:s.teamIds[1],winner_team_id:s.teamIds[result.winnerTeam],team1_player1_id:ids[0],team1_player2_id:ids[1],team2_player1_id:ids[2],team2_player2_id:ids[3],set_scores:result.scores};
 if(!readDoublesReplay(m,archive))throw Error('Full replay validation failed');
 return rpc('ace_doubles_commit_versioned_candidate_v1',{p_match_id:job.match_id,p_token:job.token,p_profile_model:job.profile_model,p_archive:archive});
}

export async function cycle(rpc,{stop=()=>false,maxSettlements=25}={}){
 if(!Number.isInteger(maxSettlements)||maxSettlements<1||maxSettlements>25)throw Error('Invalid settlement budget');
 const heartbeat=await rpc('ace_doubles_worker_heartbeat_candidate_v1',{});
 if(typeof heartbeat?.paused!=='boolean'||typeof heartbeat?.admission_enabled!=='boolean')throw Error('Invalid heartbeat');
 if(heartbeat.paused||stop())return {status:'paused',stored:0,settled:0,quarantined:0,errors:0};
 const watch=await rpc('ace_doubles_watchdog_candidate_v1',{});
 if(!Number.isInteger(watch?.quarantined_total)||watch.quarantined_total<0||!Number.isInteger(watch?.quarantined_now)||watch.quarantined_now<0||watch.quarantined_now>watch.quarantined_total)throw Error('Invalid watchdog response');
 const due=await rpc('ace_doubles_due_settlement_candidate_v1',{});
 if(!Array.isArray(due)||due.length>25||new Set(due).size!==due.length||due.some(x=>typeof x!=='string'||!uuid.test(x)))throw Error('Invalid due settlement list');
 const out={status:'ok',stored:0,settled:0,quarantined:watch.quarantined_total,errors:0};
 // Always give new reserved work a chance even if a settlement fails.
 // A disabled admission flag does not prevent draining already-owned matches.
 if(!stop()){
  try{const r=await tickVersionedDoubles(rpc);if(r?.status==='stored')out.stored++;else if(r?.status!=='idle')throw Error('Unexpected claim result');}catch{out.errors++;}
 }
 for(const match of due.slice(0,maxSettlements)){
  if(stop())break;
  // Refresh and respect an operator pause between bounded RPC operations.
  const h=await rpc('ace_doubles_worker_heartbeat_candidate_v1',{});
  if(typeof h?.paused!=='boolean')throw Error('Invalid heartbeat');
  if(h.paused)break;
  try{const r=await rpc('ace_doubles_finish_candidate_v1',{p_match_id:match});if(r?.status==='completed')out.settled++;else if(r?.status!=='already_settled')throw Error('Unexpected settlement result');}catch{out.errors++;}
 }
 return out;
}
