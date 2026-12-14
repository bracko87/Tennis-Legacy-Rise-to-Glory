import { useEffect, useRef, useState, useCallback } from 'react'
import { supabase } from '../../lib/supabase'
import { useCommerce } from '../../hooks/useCommerce'
import { tennisVoteLiveCopy } from '../../i18n/tennisVoteLiveCopy'
import { createPortal } from 'react-dom'
import { Check, Clock3, Coins, ExternalLink, ThumbsUp, X } from 'lucide-react'
import { useTranslation } from 'react-i18next'
import { TENNIS_FACEBOOK_URL } from '../../lib/communityLinks'
import { VOTE_SITES, DAILY_PROVIDERS } from '../../lib/tennisVoteSites.mjs'
import { initialSimulation, loadSimulation, storageKey, reconcile, startVote, confirmVote, isDone, startedAt, WAIT, RATING_INTERVAL } from '../../lib/tennisVoteSimulation.mjs'
import { tennisVoteCopy } from '../../i18n/tennisVoteCopy.mjs'
import '../../styles/tennis-vote-preview.css'

declare const __TL_VOTE_PREVIEW__: boolean
declare const __TL_VOTE_REWARDS__: boolean
export const tennisVoteLiveEnabled = typeof __TL_VOTE_REWARDS__ !== 'undefined' && __TL_VOTE_REWARDS__
export function isTennisVotePreview() {
  return typeof __TL_VOTE_PREVIEW__ !== 'undefined' && __TL_VOTE_PREVIEW__ &&
    typeof window !== 'undefined' && ['localhost','127.0.0.1','[::1]'].includes(window.location.hostname)
}

export default function TennisVotePreview({accountId,guest}:{accountId:string;guest:boolean}) {
  return tennisVoteLiveEnabled ? <LiveVote accountId={accountId} guest={guest}/> : <LocalVote accountId={accountId} guest={guest}/>
}
function LocalVote({accountId,guest}:{accountId:string;guest:boolean}) {
  const { i18n } = useTranslation()
  const lang = (i18n.resolvedLanguage || 'en').split('-')[0] as keyof typeof tennisVoteCopy
  const c = tennisVoteCopy[lang] || tennisVoteCopy.en
  const [now,setNow] = useState(Date.now)
  const [sim,setSim] = useState(()=>loadSimulation(window.localStorage,accountId,Date.now()))
  const [open,setOpen] = useState(false)
  const dialog = useRef<HTMLDialogElement>(null)
  const trigger = useRef<HTMLButtonElement>(null)
  useEffect(()=>{
    try { window.localStorage.setItem(storageKey(accountId),JSON.stringify(sim)) } catch {}
  },[accountId,sim])
  useEffect(()=>{
    if(!open)return
    const node=dialog.current
    node?.showModal()
    const timer=window.setInterval(()=>{const t=Date.now();setNow(t);setSim(s=>reconcile(s,t))},1000)
    return ()=>{window.clearInterval(timer);if(node?.open)node.close()}
  },[open])
  function show(){
    const t=Date.now();setNow(t);setSim(s=>reconcile(s,t));setOpen(true)
  }
  function start(site:typeof VOTE_SITES[number], event: {preventDefault:()=>void}){
    const t=Date.now(), next=startVote(sim,site.id,t)
    if(guest||site.role==='disabled'||next===sim||startedAt(next,site.id)===null){event.preventDefault();return}
    // Native anchor navigation opens the actual Tennis link on this click.
    // Only the confirmation and reward accounting are simulated.
    setNow(t);setSim(s=>startVote(s,site.id,t))
  }
  function claim(id:string){
    if(guest)return
    const t=Date.now();setNow(t);setSim(s=>confirmVote(s,id,t))
  }
  const done=DAILY_PROVIDERS.filter(p=>isDone(sim,p,now)).length
  return <>
    <button ref={trigger} type="button" className="tlg-v4-header-action tlg-vote-trigger" onClick={show} aria-label={c.title} title={c.title} aria-haspopup="dialog"><ThumbsUp size={17}/><span>{c.title}</span></button>
    {open&&createPortal(<dialog ref={dialog} className="tlg-vote-dialog" aria-labelledby="tlg-vote-title" onClose={()=>{setOpen(false);trigger.current?.focus()}}>
      <header className="tlg-vote-heading"><span className="tlg-vote-mark"><ThumbsUp size={25}/></span><div><h2 id="tlg-vote-title">{c.title}</h2><p>{c.subtitle}</p></div><button autoFocus type="button" className="tlg-vote-close" aria-label={c.close} onClick={()=>dialog.current?.close()}><X size={21}/></button></header>
      <div className="tlg-vote-body">
        <section className="tlg-vote-card">
          <h3>{c.heading}</h3><p>{c.rules}</p><p className="tlg-vote-preview-note" role="status">{c.preview}</p>
          {guest?<p>{c.guest}</p>:!sim.accepted?<div className="tlg-vote-consent"><p>{c.consent}</p><button type="button" className="tlg-vote-start" onClick={()=>setSim(s=>({...s,accepted:true}))}>{c.accept}</button></div>:<p className="tlg-vote-accepted">{c.accepted}</p>}
          <div className="tlg-vote-stats">{[[c.wallet,sim.wallet+' Coins'],[c.pending,sim.pendingCoins+' Coins'],[c.daily,done+' / '+DAILY_PROVIDERS.length],[c.premium,sim.limitedPremiumDays+' '+c.days]].map(([label,value])=><div key={label}><small>{label}</small><strong>{value}</strong></div>)}</div>
          <h3>{c.week} · {sim.cycle} / 7</h3>
          <div className="tlg-vote-days">{[1,2,3,4,5,6,7].map(day=><div key={day} className={sim.cycle>=day?'is-done':''}>{c.day} {day}<strong>{day===2||day===4?'+3':day===7?'+4':'—'}</strong></div>)}</div>
          <p>{c.weekly}</p><h3>{c.monthly} · {sim.streak} / 30</h3>
          <progress value={sim.streak} max={30} aria-label={c.monthly}/><p>{c.total}</p><p>{c.secured}: {sim.monthlyPaid} Coins</p>
          {!guest&&<div className="tlg-vote-test-controls"><button type="button" onClick={()=>setSim(s=>({...initialSimulation(),accepted:s.accepted}))}>{c.reset}</button></div>}
        </section>
        <a className="tlg-vote-card tlg-vote-facebook" href={TENNIS_FACEBOOK_URL} target="_blank" rel="noopener noreferrer"><span className="tlg-vote-facebook-icon">f</span><div><strong>{c.facebook}</strong><p>{c.facebookNote}</p></div><ExternalLink size={17}/></a>
        <div className="tlg-vote-sites">{VOTE_SITES.map(site=>{
          const completed=isDone(sim,site.id,now),t=startedAt(sim,site.id),remaining=t===null?0:Math.max(0,Math.ceil((t+WAIT-now)/1000))
          const disabled=site.role==='disabled'
          return <article className={'tlg-vote-row'+(disabled?' is-disabled':'')} key={site.id}>
            <span className="tlg-vote-site-icon"><img alt="" src={'https://www.google.com/s2/favicons?sz=64&domain='+encodeURIComponent(new URL(site.url).hostname)} onError={e=>{e.currentTarget.style.display='none'}}/><span aria-hidden="true">{site.name.slice(0,2)}</span></span>
            <div className="tlg-vote-site-name"><strong>{site.name}</strong><small>{disabled?c.disabled:site.role==='optional'?c.optional:c.self}</small></div>
            <div className="tlg-vote-interval"><Clock3 size={15}/><span>{site.role==='daily'?c.dailyLimit:c.cooldown}</span></div>
            <div className="tlg-vote-action">{disabled?<button disabled type="button">{c.disabled}</button>:guest?<a className="tlg-vote-start" href={site.url} target="_blank" rel="noopener noreferrer">{c.start}<ExternalLink size={14}/></a>:completed?<div className="tlg-vote-completed" role="status"><span className="tlg-vote-check"><Check size={26} strokeWidth={3}/></span><div><strong>{c.thanks}</strong><small>{site.role==='optional'?c.next+' '+new Date(sim.optional.confirmedAt+RATING_INTERVAL).toLocaleDateString(i18n.language):c.tomorrow}</small></div></div>:t!==null?<button type="button" disabled={remaining>0} className={remaining?'tlg-vote-start':'tlg-vote-confirm'} onClick={()=>claim(site.id)}>{remaining?remaining+'s':<><Check size={17}/>{c.confirm}</>}</button>:sim.accepted?<a className="tlg-vote-start" href={site.url} target="_blank" rel="noopener noreferrer" onClick={e=>start(site,e)}>{c.start}<ExternalLink size={14}/></a>:<button type="button" className="tlg-vote-start" disabled>{c.start}<ExternalLink size={14}/></button>}</div>
          </article>
        })}</div>
      </div>
    </dialog>,document.body)}
  </>
}

type RewardReceipt={id:string;amount:number;balanceAfter:number;reference:string}
function readRewardReceipts(value:unknown):RewardReceipt[]{
  if(!Array.isArray(value))return []
  return value.filter((r):r is RewardReceipt=>!!r&&typeof r.id==='string'&&typeof r.reference==='string'&&r.reference.startsWith('tennis-vote:v1:')&&Number.isSafeInteger(r.amount)&&r.amount>0&&Number.isSafeInteger(r.balanceAfter)&&r.balanceAfter>=0)
}
function LiveVote({accountId,guest}:{accountId:string;guest:boolean}) {
  const { i18n } = useTranslation()
  const lang = (i18n.resolvedLanguage || 'en').split('-')[0] as keyof typeof tennisVoteCopy
  const c = tennisVoteCopy[lang] || tennisVoteCopy.en
  const l=tennisVoteLiveCopy(lang)
  const commerce=useCommerce()
  const [now,setNow]=useState(Date.now)
  const [open,setOpen]=useState(false)
  const [state,setState]=useState<any>(null)
  const [busy,setBusy]=useState(false)
  const [error,setError]=useState(false)
  const [receipts,setReceipts]=useState<RewardReceipt[]>([])
  const rewardButton=useRef<HTMLButtonElement>(null)
  const reward=receipts[0]
  const lock=useRef(false)
  const offset=useRef(0)
  const mounted=useRef(true)
  const dialog=useRef<HTMLDialogElement>(null)
  const trigger=useRef<HTMLButtonElement>(null)
  useEffect(()=>{mounted.current=true;return()=>{mounted.current=false}},[])
  const request=useCallback(async(body:Record<string,unknown>)=>{
    const {data:session}=await supabase.auth.getSession()
    if(session.session?.user.id!==accountId)throw new Error('Session changed')
    const {data,error}=await supabase.functions.invoke('tennis-vote-claim',{body,headers:{Authorization:'Bearer '+session.session.access_token}})
    if(error||!data||typeof data.status!=='string')throw new Error('Unavailable')
    if(data.serverNow){offset.current=Date.parse(data.serverNow)-Date.now();setNow(Date.now()+offset.current)}
    return data
  },[accountId])
  useEffect(()=>{if(open&&reward)rewardButton.current?.focus()},[open,reward?.id])
  const update=useCallback(async(body:Record<string,unknown>={action:'status'})=>{
    if(lock.current||guest)return
    lock.current=true;setBusy(true);setError(false)
    try{
      const data=await request(body)
      if(!mounted.current)return
      if(Array.isArray(data.rewardReceipts))setReceipts(readRewardReceipts(data.rewardReceipts))
      if(body.action==='status'){setState(data);return}
      if(!['ok','started','self_confirmed','duplicate'].includes(data.status))setError(true)
      if(body.action==='reward_ack')return
      // Only a committed server receipt can trigger the success popup.
      if(data.paid>0)window.dispatchEvent(new Event('tlg-coin-balance-changed'))
      if(body.action==='claim')window.dispatchEvent(new Event('tlg-premium-status-changed'))
      const refreshed=await request({action:'status'})
      if(!mounted.current)return
      setState(refreshed)
      if(Array.isArray(refreshed.rewardReceipts))setReceipts(readRewardReceipts(refreshed.rewardReceipts))
    }catch{if(mounted.current)setError(true)}
    finally{lock.current=false;if(mounted.current)setBusy(false)}
  },[request,guest])
  useEffect(()=>{
    if(!open)return
    const node=dialog.current;node?.showModal()
    void update()
    const tick=window.setInterval(()=>setNow(Date.now()+offset.current),1000)
    const poll=window.setInterval(()=>{if(document.visibilityState==='visible')void update()},30000)
    const focus=()=>{if(document.visibilityState==='visible')void update()}
    document.addEventListener('visibilitychange',focus)
    return()=>{window.clearInterval(tick);window.clearInterval(poll);document.removeEventListener('visibilitychange',focus);if(node?.open)node.close()}
  },[open,update])
  const ready=state?.status==='ok'
  const accepted=ready&&state.enrolled===true
  const completedSites=Array.isArray(state?.completed)?state.completed:[]
  const enabledSites=Array.isArray(state?.enabledProviders)?state.enabledProviders:[]
  const requiredSites=Array.isArray(state?.requiredProviders)?DAILY_PROVIDERS.filter(p=>state.requiredProviders.includes(p)):[]
  const done=requiredSites.filter(p=>completedSites.includes(p)).length
  const cycle=state?.cycle??0,streak=state?.streak??0
  const optionalNext=Date.parse(state?.optionalNextAt??'')
  function show(){setOpen(true)}
  function start(site:typeof VOTE_SITES[number],event:{preventDefault:()=>void}){
    if(!accepted||lock.current||!enabledSites.includes(site.id)){event.preventDefault();return}
    void update({action:'start',provider:site.id})
  }
  function claim(id:string,token:string){void update({action:'claim',provider:id,token,confirmed:true})}
  return <>
    <button ref={trigger} type="button" className="tlg-v4-header-action tlg-vote-trigger" onClick={show} aria-label={c.title} title={c.title} aria-haspopup="dialog"><ThumbsUp size={17}/><span>{c.title}</span></button>
    {open&&createPortal(<dialog ref={dialog} className="tlg-vote-dialog" aria-labelledby="tlg-vote-title" onCancel={e=>{if(reward)e.preventDefault()}} onClose={()=>{setOpen(false);trigger.current?.focus()}}>
      <div inert={!!reward}>
      <header className="tlg-vote-heading"><span className="tlg-vote-mark"><ThumbsUp size={25}/></span><div><h2 id="tlg-vote-title">{c.title}</h2><p>{c.subtitle}</p></div><button autoFocus type="button" className="tlg-vote-close" aria-label={c.close} onClick={()=>dialog.current?.close()}><X size={21}/></button></header>
      <div className="tlg-vote-body">
        <section className="tlg-vote-card">
          <h3>{c.heading}</h3><p>{c.rules}</p><p>{l[10]}</p>{!guest&&!ready&&<p role="status">{busy?l[0]:l[1]}</p>}{error&&<p role="alert">{l[2]}</p>}{!guest&&<button type="button" disabled={busy} onClick={()=>void update()}>{l[3]}</button>}
          {guest?<p>{c.guest}</p>:!accepted&&ready?<div className="tlg-vote-consent"><p>{c.consent}</p><button type="button" className="tlg-vote-start" disabled={busy} onClick={()=>void update({action:"enroll",confirmed:true})}>{c.accept}</button></div>:accepted?<p className="tlg-vote-accepted">{c.accepted}</p>:null}
          <div className="tlg-vote-stats">{[[l[4],commerce.coins+' Coins'],[c.pending,(state?.pendingCoins??0)+' Coins'],[c.daily,ready?done+' / '+requiredSites.length:'—'],[c.premium,Math.ceil(((commerce.votePremium?.queued_seconds??0)+Math.max(0,(Date.parse(commerce.votePremium?.expires_at??'')||now)-now)/1000)/86400)+' '+c.days]].map(([label,value])=><div key={label}><small>{label}</small><strong>{value}</strong></div>)}</div>
          <h3>{c.week} · {cycle} / 7</h3>
          <div className="tlg-vote-days">{[1,2,3,4,5,6,7].map(day=><div key={day} className={cycle>=day?'is-done':''}>{c.day} {day}<strong>{day===2||day===4?'+3':day===7?'+4':'—'}</strong></div>)}</div>
          <p>{c.weekly}</p><h3>{c.monthly} · {streak} / 30</h3>
          <progress value={streak} max={30} aria-label={c.monthly}/><p>{c.total}</p><p>{c.secured}: {(state?.monthlyPaid??0)} Coins</p>
          
        </section>
        <a className="tlg-vote-card tlg-vote-facebook" href={TENNIS_FACEBOOK_URL} target="_blank" rel="noopener noreferrer"><span className="tlg-vote-facebook-icon">f</span><div><strong>{c.facebook}</strong><p>{c.facebookNote}</p></div><ExternalLink size={17}/></a>
        <div className="tlg-vote-sites">{VOTE_SITES.map(site=>{
          const completed=site.role==='optional'?optionalNext>now:completedSites.includes(site.id)
          const intent=state?.pendingIntents?.find((i:any)=>i.provider===site.id&&Date.parse(i.expires_at)>now)
          const remaining=intent?Math.max(0,Math.ceil((Date.parse(intent.claim_after)-now)/1000)):0
          const disabled=site.role==='disabled'
          const required=requiredSites.includes(site.id)
          const voluntary=!disabled&&(guest||!enabledSites.includes(site.id)||(!required&&site.role!=='optional'))
          return <article className={'tlg-vote-row'+(disabled?' is-disabled':'')} key={site.id}>
            <span className="tlg-vote-site-icon"><img alt="" src={'https://www.google.com/s2/favicons?sz=64&domain='+encodeURIComponent(new URL(site.url).hostname)} onError={e=>{e.currentTarget.style.display='none'}}/><span aria-hidden="true">{site.name.slice(0,2)}</span></span>
            <div className="tlg-vote-site-name"><strong>{site.name}</strong><small>{disabled?c.disabled:voluntary?l[9]:site.role==='optional'?c.optional:l[11]+' · '+c.self}</small></div>
            <div className="tlg-vote-interval"><Clock3 size={15}/><span>{voluntary?'—':site.role==='daily'?c.dailyLimit:c.cooldown}</span></div>
            <div className="tlg-vote-action">{disabled?<button disabled type="button">{c.disabled}</button>:voluntary?<a className="tlg-vote-start" href={site.url} target="_blank" rel="noopener noreferrer">{c.start}<ExternalLink size={14}/></a>:completed?<div className="tlg-vote-completed" role="status"><span className="tlg-vote-check"><Check size={26} strokeWidth={3}/></span><div><strong>{c.thanks}</strong><small>{site.role==='optional'?c.next+' '+new Date(optionalNext).toLocaleDateString(i18n.language):c.tomorrow}</small></div></div>:intent?<button type="button" disabled={remaining>0||busy} className={remaining?'tlg-vote-start':'tlg-vote-confirm'} onClick={()=>claim(site.id,intent.token)}>{remaining?remaining+'s':<><Check size={17}/>{c.confirm}</>}</button>:accepted&&!busy?<a className="tlg-vote-start" href={site.url} target="_blank" rel="noopener noreferrer" onClick={e=>start(site,e)}>{c.start}<ExternalLink size={14}/></a>:<button type="button" className="tlg-vote-start" disabled>{c.start}<ExternalLink size={14}/></button>}</div>
          </article>
        })}</div>
      </div>
      </div>
      {reward&&<div className="tlg-vote-reward-shade"><section role="alertdialog" aria-modal="true" aria-labelledby="tlg-vote-reward-title" aria-describedby="tlg-vote-reward-description" className="tlg-vote-reward-popup">
        <span className="tlg-vote-reward-symbol"><Coins size={29} aria-hidden="true"/></span>
        <h2 id="tlg-vote-reward-title">{l[5]}</h2>
        <strong className="tlg-vote-reward-amount">+{reward.amount.toLocaleString(i18n.language)} Coins</strong>
        <p id="tlg-vote-reward-description">{l[6]}</p>
        <div className="tlg-vote-reward-balance"><span>{l[7]}</span><strong>{reward.balanceAfter.toLocaleString(i18n.language)} Coins</strong></div>
        {error&&<p role="alert">{l[2]}</p>}
        <button ref={rewardButton} className="tlg-vote-confirm" type="button" disabled={busy} onClick={()=>void update({action:'reward_ack',token:reward.id})}><Check size={17}/>{l[8]}</button>
      </section></div>}
    </dialog>,document.body)}
  </>
}
