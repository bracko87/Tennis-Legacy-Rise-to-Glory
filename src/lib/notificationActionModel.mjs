// Pure presentation model; never performs a game action or changes a notification.
const UUID=/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i
const paths=new Set(['overview','skills','training','staff','calendar','rankings','national-team','schedule','equipment','finance','injuries','private-life','tennis-club','statistics','player-account','preferences','inbox','help','manual','forum','pro-packages','contact','invite-friends','referral-admin'])
export const VOTE_NOTIFICATION_ROUTE='/game/overview?notificationAction=vote'
export function safeNotificationRoute(value){
 if(typeof value!=='string'||!value.startsWith('/game/')||/[\\\u0000-\u0020]/.test(value))return null
 try{
  const url=new URL(value,'https://notification.invalid')
  if(url.origin!=='https://notification.invalid'||url.pathname!==value.split(/[?#]/)[0])return null
  const p=url.pathname.slice(6).split('/')
  if(p.length===1&&paths.has(p[0]))return value
  if(p[0]==='players'&&p.length===2&&UUID.test(p[1]))return value
  if(p[0]==='tournaments'&&UUID.test(p[1]??'')&&(p.length===2||p.length===3&&p[2]==='doubles'))return value
  if(p[0]==='manual'&&p.length===2&&/^[a-z0-9_-]+$/i.test(p[1]))return value
 }catch{}
 return null
}
const routeLabels={overview:'overview',skills:'viewSkills',training:'openTraining',staff:'openStaff',calendar:'calendar',rankings:'rankings','national-team':'openNationalTeam',schedule:'openSchedule',equipment:'viewEquipment',finance:'openFinance',injuries:'openHealth','private-life':'openPrivateLife','tennis-club':'club',statistics:'statistics','player-account':'openAccount',preferences:'preferences',inbox:'inbox',help:'help',manual:'manual',forum:'forum','pro-packages':'premium',contact:'support','invite-friends':'referral','referral-admin':'referral',players:'viewPlayer',tournaments:'viewTournament'}
function labelForRoute(to){
 const u=new URL(to,'https://notification.invalid')
 if(to===VOTE_NOTIFICATION_ROUTE)return 'voteChallenge'
 if(u.pathname==='/game/national-team'&&u.searchParams.get('tab')==='elections')return 'openElection'
 if(u.pathname==='/game/equipment'&&u.searchParams.get('tab')==='sponsors')return 'openSponsorship'
 if(u.pathname==='/game/schedule'&&u.searchParams.get('prepare')==='1')return 'openPreparation'
 if(u.pathname.endsWith('/doubles'))return 'openDoubles'
 return routeLabels[u.pathname.split('/')[2]]??'open'
}
export function notificationActionModel(notification){
 const code=String(notification.notification_code??'')
 const p=notification.payload??{}
 const stored=safeNotificationRoute(p.action_url)??safeNotificationRoute(notification.route)
 const storedUrl=stored?new URL(stored,'https://notification.invalid'):null
 const storedId=storedUrl?.pathname.startsWith('/game/tournaments/')?storedUrl.pathname.split('/')[3]:storedUrl?.searchParams.get('competition')
 const id=UUID.test(p.competition_id??'')?p.competition_id:UUID.test(storedId??'')?storedId:null
 const storedMatch=storedUrl?.searchParams.get('match')
 const match=UUID.test(p.match_id??'')?p.match_id:UUID.test(storedMatch??'')?storedMatch:null
 const tournament=id?'/game/tournaments/'+id:null
 const doubles=tournament?tournament+'/doubles':null
 const prep=id?'/game/schedule?competition='+id+'&prepare=1':'/game/schedule'
 const calendar='/game/calendar?tab=tournament-calendar'
 const actions=[]
 const add=(key,to)=>{to=safeNotificationRoute(to);if(to&&!actions.some(a=>a.to===to))actions.push({key,to,primary:actions.length===0})}
 const useStored=(prefix,fallback)=>stored&&(stored===prefix||stored.startsWith(prefix+'?')||stored.startsWith(prefix+'/'))?stored:fallback
 let guidance='review'
 if(code.startsWith('community.vote.')){
  guidance='vote'
  if(code.endsWith('.suspended')){guidance='support';add('support','/game/contact');add('voteChallenge',VOTE_NOTIFICATION_ROUTE)}
  else if(/premium_active|premium_queued/.test(code)){guidance='premium';add('premium','/game/pro-packages');add('voteChallenge',VOTE_NOTIFICATION_ROUTE)}
  else{add('voteChallenge',VOTE_NOTIFICATION_ROUTE);if(/day7|day30/.test(code))add('viewCoins','/game/pro-packages')}
 }else if(code.startsWith('doubles.')){
  const to=doubles??useStored('/game/tournaments',null)
  guidance=code.includes('invitation')?'invitation':code.includes('result')?'result':code.includes('scheduled')?'prepare':'tournament'
  const key=code==='doubles.partner.invitation'?'reviewInvitation':code==='doubles.draw.published'?'viewDoublesDraw':code==='doubles.match.result'?'viewDoublesResult':(code==='doubles.match.scheduled'||code==='doubles.match.rescheduled')?'prepareDoublesMatch':'openDoubles'
  if(to)add(key,to);else add('calendar',calendar)
  if(code.includes('scheduled')&&id)add('openPreparation',prep)
  if(tournament)add('viewTournament',tournament)
 }else if(code.startsWith('tournament.')){
  const to=tournament??useStored('/game/tournaments',null)
  const matchRoute=to&&match?to.split('?')[0]+'?match='+match:to
  if(code==='tournament.preparation.available'||code.startsWith('tournament.entry.accepted')){
   guidance='prepare';add('openPreparation',prep);if(to)add('viewTournament',to)
  }else if(code==='tournament.entry.rejected'||code==='tournament.canceled'||code==='tournament.application.withdrawn'){
   guidance='alternatives';if(to)add('viewTournament',to);add('calendar',calendar)
  }else if(code==='tournament.draw.published'){
   guidance='draw';if(to)add('viewDraw',to);else add('calendar',calendar);if(id)add('openPreparation',prep)
  }else if(code.includes('.result.')||code.includes('.match.')){
   guidance=code.includes('travel_no_show')?'travel':'result';if(matchRoute)add('viewTournament',matchRoute);else add('calendar',calendar);add('openSchedule','/game/schedule')
  }else{guidance='tournament';if(to)add('viewTournament',to);else add('calendar',calendar)}
 }else if(code.startsWith('national.')||code.startsWith('national_team.')){
  if(code.startsWith('national.captain.')){
   guidance='election';add('openElection','/game/national-team?tab=elections');add('openNationalTeam','/game/national-team')
  }else if(code==='national_team.callup'||code.startsWith('national.friendly.')||code.startsWith('national.competition.')){
   guidance='national';add(code==='national_team.callup'?'reviewCallup':'openNationalTeam','/game/national-team?tab=competition')
  }else{guidance='national';add('openNationalTeam',useStored('/game/national-team','/game/national-team'))}
 }else if(code.startsWith('club.')){
  guidance='invitation';add(code.includes('invitation')?'reviewInvitation':'club','/game/tennis-club')
 }else if(code.startsWith('player.health.')||code.startsWith('player.injury.')||code.startsWith('player.illness.')){
  guidance='health';add('openHealth','/game/injuries');add('openTraining','/game/training');if(tournament)add('viewTournament',tournament)
 }else if(code.startsWith('player.fatigue.')||code.startsWith('training.')){
  guidance=code.startsWith('player.fatigue.')?'fatigue':'training';add('openTraining',useStored('/game/training','/game/training'));add('openSchedule','/game/schedule')
 }else if(code.startsWith('player.skill.')){
  guidance='training';add('viewSkills','/game/skills');add('openTraining','/game/training')
 }else if(code.startsWith('travel.')){
  guidance='travel';add('openSchedule',useStored('/game/schedule',id?prep:'/game/schedule'));if(tournament)add('viewTournament',tournament)
 }else if(code.startsWith('equipment.technical_sponsor.')){
  guidance='sponsor';add(code.endsWith('.offer')?'openSponsorOffers':'openSponsorship','/game/equipment?tab=sponsors');add('viewEquipment','/game/equipment')
 }else if(code.startsWith('equipment.')){
  guidance='equipment';add('viewEquipment',useStored('/game/equipment','/game/equipment'))
 }else if(code.startsWith('player.private_life.')){
  guidance='finance';add('openPrivateLife','/game/private-life');add('openFinance','/game/finance')
 }else if(code.startsWith('finance.')){
  guidance='finance';add('openFinance',useStored('/game/finance','/game/finance'))
 }else if(code.startsWith('premium.')||code==='account.birthday_gift'){
  guidance=code==='account.birthday_gift'?'wallet':'premium';add(code==='account.birthday_gift'?'viewCoins':'premium','/game/pro-packages')
 }else if(code.startsWith('avatar.')){
  guidance='avatar';add('openAccount','/game/player-account')
 }else if(code.startsWith('staff.')){
  guidance='staff';add('openStaff','/game/staff')
 }else if(code.startsWith('support.')||code.startsWith('bug.')){
  guidance='support';add(stored?labelForRoute(stored):'inbox',stored??'/game/inbox')
 }else if(code.startsWith('account.')){
  guidance='account';add(stored?labelForRoute(stored):'openAccount',stored??'/game/player-account')
 }else if(stored){add(labelForRoute(stored),stored)}
 else{
  // An unknown legacy event without a valid destination is informational only.
  guidance='information'
 }
 if(p.finance&&typeof p.finance==='object')add('openFinance','/game/finance')
 const related=p.related_player_id??p.rider_id
 if(UUID.test(related??''))add('viewPlayer','/game/players/'+related)
 return {guidance,actions}
}
