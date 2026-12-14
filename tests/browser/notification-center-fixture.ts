// Isolated browser fixture. No hosted backend, credentials, or real player data.
export const user={id:'10000000-0000-4000-8000-000000000001',is_anonymous:false}
const base={user_id:user.id,player_id:null,severity:'info',route:null,payload:{},event_key:null,read_at:null,archived_at:null}
const make=(id,notification_code,title,message,more={})=>({...base,id,notification_code,title,message,created_at:new Date(Date.now()-id*60000).toISOString(),...more})
const rows=[
 make(1,'community.vote.enrolled','Challenge activated','Complete the eligible voting sites each UTC day.',{severity:'success',route:'/game/overview'}),
 make(2,'national.captain.election','National captain election is open','Register, read manifestos and vote for the association captain.',{route:'/game/overview',payload:{association_name:'Test Association',voting_deadline_label:'Season 1 · Day 14',round:1}}),
 make(3,'tournament.entry.accepted_main','Accepted · Main Draw · Test Open','Your place is confirmed for the Test Open. Prepare travel, hotel, staff and your default tactic before the tournament starts.',{severity:'success',payload:{competition_id:'20000000-0000-4000-8000-000000000002',tournament_name:'Test Open',draw_type:'main_draw'}}),
 make(4,'player.injury.detected','Injury detected','A new injury has been detected.',{severity:'error',payload:{condition_code:'test_injury',progress_percent:15}}),
 make(5,'legacy.unknown','Historical record','No valid destination was provided.',{route:'https://invalid.example'})
]
export const useAuth=()=>({user,player:null,signOut:async()=>{}})
export const useCommerce=()=>({coins:50,isPremium:false,votePremium:null})
export const useGuestTrialDisplay=()=>({state:'inactive',daysLeft:0})
export const useLocalization=()=>({localeTag:'en-US',realTimeZone:'UTC',formatNumber:n=>String(n)})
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
 rpc:async()=>({data:0,error:null}),
 auth:{getSession:async()=>({data:{session:{user,access_token:'local-fixture-only'}}})},
 functions:{invoke:async(name,options)=>{
  if(name!=='tennis-vote-claim'||options.body.action!=='status')throw Error('Unexpected fixture action')
  return {data:{status:'ok',enrolled:true,serverNow:new Date().toISOString(),trackedProviders:['browsergameradar'],requiredProviders:['browsergameradar'],enabledProviders:['browsergameradar'],completed:[],rewardCompleted:[],pendingIntents:[],pendingCoins:0,cycle:0,streak:0,monthlyPaid:0},error:null}
 }}
}
