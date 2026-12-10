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

// Use only revealed point data. The game checkpoint advances at the last
// revealed point of each game, including a tie-break or set-ending game.
export function servingSide(live, connected) {
  if (connected !== true || live?.status !== 'active') return null;
  const p = live.last_point;
  if (!p || (p.server !== 0 && p.server !== 1) ||
      !Array.isArray(p.points) || p.points.length !== 2 ||
      !p.points.every(n => Number.isInteger(n) && n >= 0) ||
      !Number.isInteger(live.total_points) ||
      !Number.isInteger(live.visible_total_points) ||
      live.visible_total_points < live.total_points ||
      p.number !== live.visible_total_points) return null;
  const n = p.points[0] + p.points[1];
  if (n < 1) return null;
  const gameEnded = live.visible_total_points === live.total_points;
  if (!p.tiebreak) return gameEnded ? 1 - p.server : p.server;
  // Tie-break: first server plays one point, then players alternate every two.
  // At its end, the receiver of the first tie-break point serves the new set.
  if (gameEnded) {
    const lastWasFirstServer = n === 1 || Math.floor((n - 2) / 2) % 2 === 1;
    return lastWasFirstServer ? 1 - p.server : p.server;
  }
  return n % 2 === 1 ? 1 - p.server : p.server;
}
