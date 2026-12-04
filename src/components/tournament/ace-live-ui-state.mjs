// Pure presentation guards: never grant ownership or advance the server clock.
export function canSubmitCoaching(live, connected) {
  return connected === true && live?.status === 'active' && live.clock_paused !== true
    && live.coaching_open === true && (live.own_side === 0 || live.own_side === 1)
    && typeof live.own_player_id === 'string' && live.own_player_id.length > 0
    && Number.isInteger(live.revision) && live.revision >= 0;
}
export function acceptedCoaching(reply, revision, side) {
  return reply?.status === 'accepted' && reply.revision === revision && reply.side === side;
}
export function scoreColumns(completedSets, status) {
  const count = Math.max(0, Math.min(5, Number.isInteger(completedSets) ? completedSets : 0));
  const activeSet = status === 'settling' || count === 5 ? null : count + 1;
  const setNumbers = Array.from({length:Math.max(3, count, activeSet ?? 0)},(_,i)=>i+1);
  return {activeSet,setNumbers};
}
export function visibleAnalysis(data, visiblePoints) {
  return data && ['active','settling'].includes(data.status) && Number.isInteger(data.visible_points)
    && data.visible_points >= 0 && data.visible_points <= visiblePoints
    && Array.isArray(data.stats) && data.stats.length === 2 ? data : null;
}
export function authorizedPeople(info, ownSide) {
  if ((ownSide!==0 && ownSide!==1) || !Array.isArray(info?.players) || info.players.length!==2) return null;
  const own=info.players[ownSide],opponent=info.players[1-ownSide];
  if(own?.visibility!=='own'||!['observed','scouted'].includes(opponent?.visibility))return null;
  if(!own.skills||!opponent.skills)return null;
  return info.players;
}
