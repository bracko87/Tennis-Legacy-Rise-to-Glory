import { DAILY_PROVIDERS } from './tennisVoteSites.mjs'
export const DAY=86400000, WAIT=30000, EXPIRY=1800000, RATING_INTERVAL=5*DAY
export const utcDay=t=>new Date(t).toISOString().slice(0,10)
export const initialSimulation=()=>({version:1,wallet:100,accepted:false,events:[],pending:{},cycle:0,streak:0,pendingCoins:0,monthlyPaid:0,lastCompleted:null,limitedPremiumDays:0,optional:{startedAt:null,confirmedAt:null},history:[]})
export const storageKey=id=>'tlg:community-vote-preview:v1:'+id
export function loadSimulation(storage,id,now){
 try {
  const s=JSON.parse(storage.getItem(storageKey(id)))
  if(s?.version===1&&typeof s.accepted==='boolean'&&Array.isArray(s.events)&&s.pending&&s.optional&&Array.isArray(s.history)&&['wallet','cycle','streak','pendingCoins','monthlyPaid','limitedPremiumDays'].every(k=>Number.isSafeInteger(s[k])&&s[k]>=0))return reconcile(s,now)
 }catch{}
 return initialSimulation()
}
export function reconcile(state,now){
 const today=utcDay(now), yesterday=utcDay(now-DAY)
 let s=state
 const pending=Object.fromEntries(Object.entries(s.pending).filter(([p,t])=>DAILY_PROVIDERS.includes(p)&&Number.isFinite(t)&&t<=now&&now-t<EXPIRY&&utcDay(t)===today))
 if(Object.keys(pending).length!==Object.keys(s.pending).length)s={...s,pending}
 if(s.optional.startedAt!==null&&(now-s.optional.startedAt>=EXPIRY||now<s.optional.startedAt))s={...s,optional:{...s.optional,startedAt:null}}
 if(s.lastCompleted&&s.lastCompleted<yesterday)s={...s,cycle:0,streak:0,pendingCoins:0,monthlyPaid:0,lastCompleted:null,history:[...s.history,{day:today,kind:'reset'}]}
 return s
}
export function ratingDone(s,now){return s.optional.confirmedAt!==null&&now<s.optional.confirmedAt+RATING_INTERVAL}
export function isDone(s,p,now){return p==='onlinesportmanagers'?ratingDone(s,now):s.events.some(e=>e.provider===p&&e.day===utcDay(now))}
export function startedAt(s,p){return p==='onlinesportmanagers'?s.optional.startedAt:s.pending[p]??null}
export function startVote(state,p,now){
 const s=reconcile(state,now)
 if(!s.accepted||isDone(s,p,now)||startedAt(s,p)!==null)return s
 if(p==='onlinesportmanagers')return {...s,optional:{...s.optional,startedAt:now}}
 if(!DAILY_PROVIDERS.includes(p))return s
 return {...s,pending:{...s.pending,[p]:now}}
}
export function confirmVote(state,p,now){
 const s=reconcile(state,now),t=startedAt(s,p),day=utcDay(now)
 if(!s.accepted||t===null||now-t<WAIT||now-t>=EXPIRY||isDone(s,p,now))return s
 if(p==='onlinesportmanagers')return {...s,optional:{startedAt:null,confirmedAt:now}}
 if(!DAILY_PROVIDERS.includes(p)||utcDay(t)!==day)return s
 const pending={...s.pending};delete pending[p]
 const events=[...s.events,{provider:p,day,at:now}]
 const next={...s,pending,events}
 if(s.lastCompleted===day||!DAILY_PROVIDERS.every(id=>events.some(e=>e.day===day&&e.provider===id)))return next
 const cycle=s.cycle+1,streak=s.streak+1
 const milestone=cycle===2||cycle===4?3:cycle===7?4:0
 let held=s.pendingCoins+milestone,paid=0,premium=0
 if(cycle===7){paid=held;held=0}
 if(streak===30){paid=45-s.monthlyPaid;held=0;premium=10}
 const kind=streak===30?'day30':cycle===7?'day7':cycle===2?'day2':cycle===4?'day4':'daily'
 return {...next,lastCompleted:day,cycle:streak===30||cycle===7?0:cycle,streak:streak===30?0:streak,pendingCoins:held,wallet:s.wallet+paid,monthlyPaid:streak===30?0:s.monthlyPaid+paid,limitedPremiumDays:s.limitedPremiumDays+premium,history:[...s.history,{day,kind}]}
}
