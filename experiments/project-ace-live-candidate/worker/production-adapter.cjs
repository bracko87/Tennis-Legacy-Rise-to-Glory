'use strict';
// Converts exact archived RPC envelopes into Ace inputs. Never import adjusted Legacy ratings.
const core=require('./worker-core.cjs'),engine=require('./engine.cjs');
const assert=require('node:assert/strict');
const keys=['approach','rally','serve','servePlacement','returnGame','returnPosition','courtPosition','target','risk'];
const healthKeys=['serve','return_skill','movement','backhand','forehand','stamina','volley','smash'];
const clamp=(x,l,h)=>Math.max(l,Math.min(h,x));
function n(x,k,l=0,h=100){assert(typeof x==='number'&&Number.isFinite(x)&&x>=l&&x<=h,`Invalid ${k}`);return x;}
const aliases={approach:{Conservative:'Defensive'},rally:{'Short points':'Shorten points','Long points':'Extend rallies'},serve:{'Aggressive first serve':'Power serving','High percentage':'Safe first serve'},returnGame:{'Deep neutral return':'Safe return'},courtPosition:{'Step inside':'Inside baseline'},risk:{'High risk':'Aggressive','Low risk':'Safe'}};
function tactics(t){return Object.fromEntries(keys.map(k=>{assert(typeof t?.[k]==='string',`Missing tactic ${k}`);return [k,aliases[k]?.[t[k]]??t[k]];}));}
function player(p,w){const b=p.base,a=p.support,inj=p.injury;
 assert(b.player_id===p.player_id&&a.player_id===p.player_id,'Profile identity mismatch');assert(inj?.can_compete===true,'Medical clearance required');
 const c=b.condition,t=b.technical,h=b.physical,r=b.ratings,e=a.equipment_support,m=a.equipment_missing,st=a.staff_support;
 const support={equipment:Object.fromEntries(['serve','return','rally','net'].map(k=>[k,n(e[`effective_${k}_pct`],k,-4,4)])),missing:Object.fromEntries(['racket','shoes','apparel'].map(k=>{assert(typeof m[k]==='boolean',`Missing flag ${k}`);return [k,m[k]];})),staffMultiplier:n(st.match_multiplier,'staff multiplier',1,1.02)};
 const skill_modifiers=Object.fromEntries(healthKeys.filter(k=>Object.hasOwn(inj.skill_modifiers,k)).map(k=>[k,n(inj.skill_modifiers[k],k,-.4,0)]));
 const weather={environment:w.environment,temperature_c:n(w.temperature_c,'temperature',7,39),wind_kmh:n(w.wind_kmh,'wind',0,26),precipitation:w.precipitation,heat_index:n(w.heat_index,'heat',0,.55),wind_index:n(w.wind_index,'wind index',0,.45)};
 const result={name:b.name,serve:n(r.serve,'serve'),return:n(r.return,'return'),rally:n(r.rally,'rally'),rawServe:n(t.serve,'raw serve'),forehand:n(t.forehand,'forehand'),backhand:n(t.backhand,'backhand'),fitness:n(h.fitness,'fitness'),stamina:n(h.stamina,'stamina'),movement:n(h.movement,'movement'),fatigue:n(c.fatigue,'fatigue'),sharpness:n(c.sharpness,'sharpness'),morale:n(c.morale,'morale'),confidence:n(c.confidence,'confidence'),focus:n(c.focus,'focus'),surfaceMultiplier:n(b.surface_multiplier,'surface multiplier',.95,1.05),style:b.playing_style,hand:p.hand,equipment:'standard',officialScoring:{...support,sourceBridgeSha256:core.digest({id:p.player_id,support})},officialHealth:{weather,injury:{can_compete:true,skill_modifiers}}};return result;
}
function start(snapshot,{version=core.VERSION}={}){assert(snapshot?.schema==='ace-production-input-v1'&&Array.isArray(snapshot.players)&&snapshot.players.length===2,'Invalid snapshot');assert(snapshot.players[0].player_id!==snapshot.players[1].player_id,'Duplicate participants');assert(['ATP','WTA'].includes(snapshot.world),'Invalid world');assert(['hard','clay','grass'].includes(snapshot.surface),'Invalid surface');
 const gs=snapshot.category==='grand_slam_2000';let cp=core.start(snapshot.match_id,{version,players:snapshot.players.map(p=>player(p,snapshot.weather)),surface:snapshot.surface,seed:n(snapshot.seed,'seed',0,4294967295),bestOf:gs&&snapshot.world==='ATP'?5:3,decidingTiebreak:gs?10:7});let s=cp.state;
 snapshot.players.forEach((p,i)=>{s=engine.queueTactics(s,i,tactics(p.tactics));});return core.wrap(cp.matchId,0,s);
}
function label(a,b){return a>=4?(a>b?'AD':'40'):(['0','15','30','40'][a]);}
// Legacy UI schema, no probability, unrevealed events, raw profile or private tactic fields.
function replay(cp,expected){const f=core.project(cp,expected),s=cp.state;let sets=[0,0],games=[0,0],set=1,units=0;const ev=[];let long=0,deuce=0,tb=0;
 function push(kind,description,points,game,delta){units+=delta;ev.push({unit:units,kind,description,p1_sets:sets[0],p2_sets:sets[1],p1_games:games[0],p2_games:games[1],p1_points:points[0],p2_points:points[1],set_number:set,game_number:game});}
 for(const e of s.events){if(e.kind==='point'){if(e.long)long++;if(!e.tiebreak&&e.points[0]===3&&e.points[1]===3)deuce++;let d=e.ace?`${s.players[e.server].name} ace`:e.df?`${s.players[e.server].name} double fault`:e.ue?`${s.players[1-e.winner].name} unforced error`:`${s.players[e.winner].name} winner`;push('point',d,e.tiebreak?e.points:[label(e.points[0],e.points[1]),label(e.points[1],e.points[0])],games[0]+games[1]+1,e.long?5:3);}
 else if(e.kind==='game_end'){games=e.games;push('game_end',`Game ${games[0]+games[1]} — ${games.join('–')}`,['0','0'],games[0]+games[1],3);}
 else if(e.kind==='set_end'){sets=e.sets;games=e.games;if(e.tiebreak)tb++;push('set_end',`Set ${set} completed`,['0','0'],games[0]+games[1],10);set++;games=[0,0];}
 else if(e.kind==='match_end'){set=s.completedSets.length;push('match_end','Match completed',['0','0'],0,4);}}
 const duration=clamp(240+f.points*3+f.games*8+deuce*4+tb*45+Math.max(0,f.sets.length-2)*90+long*2,480,1800);
 const events=ev.map(({unit,...e})=>({...e,offset_seconds:Math.round(unit/units*duration)}));
 const score=f.sets.map(x=>`${x.player1_games}-${x.player2_games}${x.player1_tiebreak_points===null?'':`(${Math.min(x.player1_tiebreak_points,x.player2_tiebreak_points)})`}`).join(' ');
 return {engine_version:s.version,final_score:{score,sets:f.sets},sets:f.sets,player1_stats:f.stats[0],player2_stats:f.stats[1],events,replay_duration_seconds:duration,total_points:f.points,total_games:f.games,winner_side:f.winner,metadata:{weather:f.weather,estimated_match_minutes:clamp(Math.round(f.games*5+f.points*.13),60,420),deuce_count:deuce,tiebreak_count:tb,long_rally_points:long,checkpoint_sha256:cp.sha256}};
}
module.exports={start,tactics,replay};
