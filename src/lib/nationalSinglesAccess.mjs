function nationalSinglesAccess(fixture,slot,playerId,revealed){
  if(revealed!==true||!fixture||!slot||slot.discipline!=='singles'||typeof fixture.engine_competition_id!=='string'||!fixture.engine_competition_id||typeof slot.engine_match_id!=='string'||!slot.engine_match_id||slot.engine_doubles_match_id!=null)return null;
  const h=slot.home_players?.player1_id,a=slot.away_players?.player1_id;
  if(typeof h!=='string'||!h||typeof a!=='string'||!a||h===a||slot.home_players?.player2_id!=null||slot.away_players?.player2_id!=null)return null;
  if(!['scheduled','in_progress','completed'].includes(slot.status))return null;
  const own=typeof playerId==='string'&&(playerId===h||playerId===a);
  return {matchId:slot.engine_match_id,own,preMatch:own&&slot.status==='scheduled',canView:true};
}
export {nationalSinglesAccess};
