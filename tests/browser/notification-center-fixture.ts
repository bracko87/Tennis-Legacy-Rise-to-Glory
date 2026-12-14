// Isolated browser fixture. No hosted backend, credentials, or real player data.
export const user={id:'10000000-0000-4000-8000-000000000001',is_anonymous:false}
const base={user_id:user.id,player_id:null,severity:'info',route:null,payload:{},event_key:null,read_at:null,archived_at:null}
const make=(id,notification_code,title,message,more={})=>({...base,id,notification_code,title,message,created_at:new Date(Date.now()-id*60000).toISOString(),...more})
const rows=[
 make(1,'community.vote.enrolled','Challenge activated','Complete the eligible voting sites each UTC day.',{severity:'success',route:'/game/overview'}),
 make(2,'national.captain.election','National captain election is open','Register, read manifestos and vote for the association captain.',{route:'/game/overview',payload:{association_name:'Test Association',voting_deadline_label:'Season 1 · Day 14',round:1}}),
 make(3,'tournament.entry.accepted_main','Accepted · Main Draw · Test Open','Your place is confirmed for the Test Open. Prepare travel, hotel, staff and your default tactic before the tournament starts.',{severity:'success',payload:{competition_id:'20000000-0000-4000-8000-000000000002',tournament_name:'Test Open',draw_type:'main_draw'}}),
 make(4,'player.injury.detected','Injury detected','A new injury has been detected.',{severity:'error',payload:{condition_code:'test_injury',progress_percent:15}}),
 make(5,'legacy.unknown','Historical record','No valid destination was provided.',{route:'https://invalid.example'}),
 make(6,'doubles.match.rescheduled','Doubles match rescheduled · Fixture Challenger','Previous (game time): 10:00. New (game time): 20:00. The scheduler recorded a scheduling conflict.',{severity:'warning',route:'/game/tournaments/20000000-0000-4000-8000-000000000002/doubles',payload:{competition_id:'20000000-0000-4000-8000-000000000002',tournament_name:'Fixture Challenger',match_id:'30000000-0000-4000-8000-000000000003',season_week:4,day:4,start_minute:1200,court_number:2,previous_season_week:4,previous_day:4,previous_start_minute:600,previous_court_number:2,schedule_reason:'conflict_rescheduled'}})
]
export const useAuth=()=>({user,player:null,signOut:async()=>{}})
export const useCommerce=()=>({coins:50,isPremium:false,votePremium:null})
export const useGuestTrialDisplay=()=>({state:'inactive',daysLeft:0})
export const useLocalization=()=>({localeTag:'en-US',realTimeZone:'UTC',formatNumber:n=>String(n),formatCurrency:n=>'$'+Number(n).toLocaleString('en-US'),formatRealDate:n=>new Date(n).toISOString()})
const refresh=async()=>{}
export const useGameClock=()=>({refresh,loading:false,error:null,speedMultiplier:10,totalGameSeconds:((2+3*7+3)*86400+19*3600)})
export const competitionId='20000000-0000-4000-8000-000000000002'
export const matchId='30000000-0000-4000-8000-000000000003'
const opponentId='40000000-0000-4000-8000-000000000004'
const tournament={competition_id:competitionId,tournament_name:'Fixture Challenger',city:'Fujairah',country_code:'AE',category_code:'challenger_100',surface:'hard',season_week:4,entry_status:'accepted',draw_type:'main_draw',discipline:'doubles'}
const match={...tournament,match_id:matchId,round_label:'Quarterfinal',day:4,status:'scheduled',scheduled_start_minute:1200,court_number:2,partner_name:'Fixture Partner',opponent_team_name:'Opponent A / Opponent B',opponent_players:[{id:'40000000-0000-4000-8000-000000000004',name:'Opponent A',country_code:'XK'},{id:'40000000-0000-4000-8000-000000000005',name:'Opponent B',country_code:'MY'}],opponent_id:opponentId,opponent_first_name:'Fixture',opponent_last_name:'Opponent',opponent_country_code:'DE'}
const dashboard={game_day:{season:1,month:1,day:27,absolute_day:27,season_week:4},player:{id:user.id,world:'ATP',current_rank:342,ranking_points:100},next_tournament:tournament,next_match:match,latest_result:{...match,won:false,player_side:1,sets:[{set_number:1,player1_games:3,player2_games:6},{set_number:2,player1_games:2,player2_games:6}]},today_tournaments:[],game_news:[],career_news:[],finance:{balance:100,season_income:100,season_expenses:50,season_net:50,recent_transactions:[],upcoming_commitments:[]},season_stats:{matches:3,wins:1,losses:2,win_pct:33.3,titles:0,aces:1,winners:2,unforced_errors:4,total_points_won:10},training:{activity_type:'rest',eligible:true,plan:{},skills:{}},equipment:{loadout:{}},club:{club:null,coins_balance:50},staff:{active_count:0,weekly_payroll:0}}
const rpcData={
 get_overview_dashboard_v2:dashboard,
 get_my_private_life_career_v1:{home_base:{city:'Zrenjanin',country_code:'RS',nationality:'RS'},current_location:{city:'Fujairah',country_code:'AE'}},
 get_premium_ranking_protection_v1:{premium:true,locked:false,contributions:[{contribution_id:'fixture',tournament_name:'Fixture Ranking Tournament',source_result_label:'Round of 32',ranking_points:20,expiration_season:2,expiration_week:4,expiration_month:1,expiration_day:27,days_remaining:21,next_edition_scheduled:true}]},
 get_tournament_doubles_hub_v1:{core:{announced_team_prize_pool_usd:40600,winner_points:100,draw_size:16},my_team:{partner_name:'Fixture Partner'}},
 get_tournament_doubles_draw_v1:[{match_id:matchId,scheduled_season_week:4,scheduled_day:4,scheduled_start_minute:1200,match_status:'scheduled'}],
 get_tournament_detail_v1:{season_number:1,winner_points:100,main_draw_capacity:32},
 get_overview_private_life_preview_v1:{assets:[],investment_count:0,investment_value:0}
}
export default function useUnreadNotificationCount(){return {unreadCount:rows.filter(r=>!r.read_at&&!r.archived_at).length}}
function query(){
 let selection=null
 const filters=[]
 const q={
  select(){return q},
  update(values){selection=values;return q},
  eq(k,v){filters.push(r=>r[k]===v);return q},
  is(k,v){filters.push(r=>r[k]===v);return q},
  order(){return q},
  limit(){return q},
  then(resolve,reject){
   const selected=rows.filter(r=>filters.every(f=>f(r)))
   if(selection)selected.forEach(r=>Object.assign(r,selection))
   return Promise.resolve({data:selected.map(r=>({...r})),error:null}).then(resolve,reject)
  }
 }
 return q
}
export const supabase={
 from(name){if(name!=='user_notifications')throw Error('Unexpected fixture table '+name);return query()},
 channel(){const c={on:()=>c,subscribe:()=>c};return c},
 removeChannel:async()=>{},
 rpc:async(name)=>({data:rpcData[name]??0,error:null}),
 auth:{getSession:async()=>({data:{session:{user,access_token:'local-fixture-only'}}})},
 functions:{invoke:async(name,options)=>{
  if(name!=='tennis-vote-claim'||options.body.action!=='status')throw Error('Unexpected fixture action')
  return {data:{status:'ok',enrolled:true,serverNow:new Date().toISOString(),trackedProviders:['browsergameradar'],requiredProviders:['browsergameradar'],enabledProviders:['browsergameradar'],completed:[],rewardCompleted:[],pendingIntents:[],pendingCoins:0,cycle:0,streak:0,monthlyPaid:0},error:null}
 }}
}
