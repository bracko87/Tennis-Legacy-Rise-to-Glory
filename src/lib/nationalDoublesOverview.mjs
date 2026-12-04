function nationalDoublesOverview(fixture,slot){
  if(!fixture||!slot||slot.discipline!=='doubles'||slot.status!=='completed'||typeof slot.engine_doubles_match_id!=='string'||!slot.engine_doubles_match_id)return null;
  const home=fixture.home_association_id,away=fixture.away_association_id;
  if(typeof home!=='string'||!home||typeof away!=='string'||!away||home===away||![home,away].includes(slot.winner_association_id))return null;
  const h=slot.home_players,a=slot.away_players;
  const ids=[h?.player1_id,h?.player2_id,a?.player1_id,a?.player2_id];
  if(ids.some(x=>typeof x!=='string'||!x)||new Set(ids).size!==4)return null;
  // Association IDs are presentation-only side keys, not tournament team IDs.
  // The actual engine match ID is the archive lookup key.
  return {match_id:slot.engine_doubles_match_id,round_number:1,round_label:'National Doubles',match_number:slot.slot_order,bracket_size:2,scheduled_season_week:0,scheduled_day:0,scheduled_start_minute:null,court_number:null,match_status:'completed',team1_id:home,team2_id:away,winner_team_id:slot.winner_association_id,team1_player1_id:ids[0],team1_player2_id:ids[1],team2_player1_id:ids[2],team2_player2_id:ids[3],team1_player1_first_name:h.player1_name??null,team1_player2_first_name:h.player2_name??null,team2_player1_first_name:a.player1_name??null,team2_player2_first_name:a.player2_name??null,team1_player1_last_name:null,team1_player2_last_name:null,team2_player1_last_name:null,team2_player2_last_name:null};
}
export {nationalDoublesOverview};
