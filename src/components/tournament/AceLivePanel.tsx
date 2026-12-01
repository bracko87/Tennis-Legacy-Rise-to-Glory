import { useEffect, useState } from 'react'
import { supabase } from '../../lib/supabase'

type Point = { number: number; winner: 0 | 1; server: 0 | 1; points: [number, number]; tiebreak: boolean; ace: boolean; df: boolean; ue: boolean; game: number; set: number }
type Live = { status: 'active' | 'settling' | 'complete' | 'unavailable'; revision: number; sets: [number, number]; games: [number, number]; completed_sets?: { games: [number, number] }[]; total_points: number; visible_total_points: number; recent_points: Point[]; last_point: Point | null; own_side: number | null; own_player_id: string | null; coaching_open: boolean }
const options: Record<string, readonly string[]> = {
  approach: ['Defensive', 'Balanced', 'Aggressive'], rally: ['Shorten points', 'Balanced rallies', 'Extend rallies'], serve: ['Safe first serve', 'Balanced', 'Power serving', 'Serve + 1'], returnGame: ['Safe return', 'Balanced', 'Attack second serve', 'Aggressive return'], target: ['Automatic', 'Backhand', 'Forehand', 'Movement', 'Stamina', 'Second serve'], servePlacement: ['Automatic', 'Wide', 'Body', 'T'], returnPosition: ['Normal', 'Closer', 'Deeper'], courtPosition: ['Normal baseline', 'Deep baseline', 'Inside baseline', 'Net attack'], risk: ['Balanced', 'Safe', 'Aggressive'],
}
const labels: Record<string, string> = {approach:'Approach',rally:'Rally length',serve:'Serve',returnGame:'Return',target:'Target',servePlacement:'Serve placement',returnPosition:'Return position',courtPosition:'Court position',risk:'Risk'}
function pointScore(p: Point, side: 0 | 1) { const a=p.points[side],b=p.points[1-side]; return p.tiebreak ? String(a) : a>=4 ? (a>b?'AD':'40') : (['0','15','30','40'][a] ?? '40') }
export default function AceLivePanel({matchId, names, onActive}: {matchId:string; names:[string,string]; onActive:(active:boolean)=>void}) {
  const [live,setLive]=useState<Live|null>(null)
  const [draft,setDraft]=useState<Record<string,string>>({})
  const [message,setMessage]=useState('')
  const [busy,setBusy]=useState(false)
  useEffect(()=>{
    let cancelled=false, timer=0, wasActive=false
    setLive(null);setDraft({});setMessage('');onActive(false)
    async function poll(){
      try {
        const {data,error}=await supabase.rpc('ace_live_get_v1',{p_match_id:matchId})
        if(cancelled)return
        if(error){if(wasActive){setMessage('Live connection interrupted. Retrying…');timer=window.setTimeout(()=>void poll(),1500)}return}
        const next=data as Live|null
        if(next?.status==='complete'){setLive(null);onActive(false);return}
        if(next?.status==='active'||next?.status==='settling'){wasActive=true;setLive(next);onActive(true)}
        else if(!wasActive){setLive(null);onActive(false)}
        timer=window.setTimeout(()=>void poll(),1000)
      } catch { if(!cancelled)timer=window.setTimeout(()=>void poll(),2000) }
    }
    void poll()
    return ()=>{cancelled=true;window.clearTimeout(timer);onActive(false)}
  },[matchId,onActive])
  if(!live)return null
  const lp=live.last_point
  const point=lp&&live.visible_total_points>live.total_points?lp:null
  const submit=async()=>{
    if(!live.coaching_open||!live.own_player_id||busy||!Object.keys(draft).length)return
    setBusy(true);setMessage('')
    try {const {error}=await supabase.rpc('ace_live_coach_v1',{p_match_id:matchId,p_player_id:live.own_player_id,p_expected_revision:live.revision,p_patch:draft});if(error)throw error;setDraft({});setMessage('Tactics queued for the next game.')}
    catch {setMessage('Coaching window closed or connection failed. Try again at the next changeover.')}
    finally{setBusy(false)}
  }
  return <section className="tlg-replay-state" aria-label="Project Ace live match" style={{display:'grid',gap:12,textAlign:'left'}}>
    <header className="tlg-replay-head"><div><span>Project Ace · Live singles</span><p>Real-time points · coaching applies at the next game</p></div><strong className="live">LIVE</strong></header>
    <div role="table" aria-label="Live score" style={{display:'grid',gap:8}}>
      {([0,1] as const).map(side=><div role="row" key={side} style={{display:'grid',gridTemplateColumns:'minmax(120px,1fr) repeat(3,minmax(45px,auto))',gap:10}}><strong>{names[side]}</strong><span>Sets {live.sets?.[side]??0}</span><span>Games {live.games?.[side]??0}</span><strong>{point?pointScore(point,side):'0'}</strong></div>)}
      {!!live.completed_sets?.length&&<small>Completed sets: {live.completed_sets.map(x=>x.games.join('–')).join(' · ')}</small>}
    </div>
    <div className="tlg-replay-lock-note"><strong>{live.own_side==null?'Spectator view':live.coaching_open?'Coaching window open':'Live game in progress'}</strong><span>Points played: {live.visible_total_points??0}. The result is not generated before the match.</span></div>
    {live.own_side!=null&&<div style={{display:'grid',gap:8}}><strong>Live tactics</strong><div style={{display:'grid',gridTemplateColumns:'repeat(auto-fit,minmax(140px,1fr))',gap:8}}>{Object.entries(options).map(([k,values])=><label key={k} style={{display:'grid',gap:4}}>{labels[k]}<select value={draft[k]??''} onChange={e=>setDraft(old=>{const next={...old};if(e.target.value)next[k]=e.target.value;else delete next[k];return next})}><option value="">Keep current</option>{values.map(v=><option key={v}>{v}</option>)}</select></label>)}</div><button type="button" className="tlg-replay-watch-button" disabled={!live.coaching_open||busy||!Object.keys(draft).length} onClick={()=>void submit()}>{live.coaching_open?'Apply next-game tactics':'Waiting for next coaching window'}</button><small role="status">{message}</small></div>}
    <div className="tlg-replay-feed"><header><span>Latest points</span><strong>Live timeline</strong></header>{[...(live.recent_points??[])].reverse().map(e=><div key={e.number}><span>#{e.number}</span><strong>{names[e.df?e.server:e.ue?(1-e.winner) as 0|1:e.winner]} {e.ace?'ace':e.df?'double fault':e.ue?'unforced error':'winner'}</strong><small>Set {e.set} · Game {e.game}</small></div>)}</div>
  </section>
}
