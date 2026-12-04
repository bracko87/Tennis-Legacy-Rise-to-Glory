import { useEffect, useRef, useState, type ReactNode } from 'react'
import '../../styles/ace-live-match.css'
import { supabase } from '../../lib/supabase'
import AceLiveInsights from './AceLiveInsights'
import { canSubmitCoaching, acceptedCoaching, scoreColumns } from './ace-live-ui-state.mjs'

type Point = { number: number; winner: 0 | 1; server: 0 | 1; points: [number, number]; tiebreak: boolean; ace: boolean; df: boolean; ue: boolean; game: number; set: number }
type Live = { status: 'active' | 'settling' | 'complete' | 'unavailable'; revision: number; sets: [number, number]; games: [number, number]; completed_sets?: { games: [number, number] }[]; total_points: number; visible_total_points: number; recent_points: Point[]; last_point: Point | null; own_side: number | null; own_player_id: string | null; coaching_open: boolean; clock_paused?: boolean; next_at?: string | null }
const options: Record<string, readonly string[]> = {
  approach: ['Defensive', 'Balanced', 'Aggressive'], rally: ['Shorten points', 'Balanced rallies', 'Extend rallies'], serve: ['Safe first serve', 'Balanced', 'Power serving', 'Serve + 1'], returnGame: ['Safe return', 'Balanced', 'Attack second serve', 'Aggressive return'], target: ['Automatic', 'Backhand', 'Forehand', 'Movement', 'Stamina', 'Second serve'], servePlacement: ['Automatic', 'Wide', 'Body', 'T'], returnPosition: ['Normal', 'Closer', 'Deeper'], courtPosition: ['Normal baseline', 'Deep baseline', 'Inside baseline', 'Net attack'], risk: ['Balanced', 'Safe', 'Aggressive'],
}
const labels: Record<string, string> = {approach:'Approach',rally:'Rally length',serve:'Serve',returnGame:'Return',target:'Target',servePlacement:'Serve placement',returnPosition:'Return position',courtPosition:'Court position',risk:'Risk'}
function pointScore(p: Point, side: 0 | 1) { const a=p.points[side],b=p.points[1-side]; return p.tiebreak ? String(a) : a>=4 ? (a>b?'AD':'40') : (['0','15','30','40'][a] ?? '40') }
export default function AceLivePanel({matchId, names, identities, matchLabel, onActive}: {
  matchId: string; names: [string, string]; identities: [ReactNode, ReactNode]; matchLabel?: string; onActive: (active:boolean)=>void
}) {
  const [live,setLive]=useState<Live|null>(null)
  const [draft,setDraft]=useState<Record<string,string>>({})
  const [message,setMessage]=useState('')
  const [busy,setBusy]=useState(false)
  const [connected,setConnected]=useState(false)
  const request=useRef<{matchId:string,token:object}|null>(null)
  const generation=useRef<object>({})
  useEffect(()=>{
    let cancelled=false, timer=0, wasActive=false
    generation.current={};request.current=null
    setLive(null);setDraft({});setMessage('');setBusy(false);setConnected(false);onActive(false)
    async function poll(){
      try {
        const {data,error}=await supabase.rpc('ace_live_get_v1',{p_match_id:matchId})
        if(cancelled)return
        if(error){setConnected(false);timer=window.setTimeout(()=>void poll(),wasActive?1500:4000);return}
        const next=data as Live|null
        if(next?.status==='complete'){setConnected(false);setLive(null);onActive(false);return}
        if(next?.status==='active'||next?.status==='settling'){wasActive=true;setConnected(true);setLive(next);onActive(true)}
        else {setConnected(false);if(!wasActive){setLive(null);onActive(false)}}
        timer=window.setTimeout(()=>void poll(),1000)
      } catch { if(!cancelled){setConnected(false);timer=window.setTimeout(()=>void poll(),2000)} }
    }
    void poll()
    return ()=>{cancelled=true;generation.current={};request.current=null;window.clearTimeout(timer);onActive(false)}
  },[matchId,onActive])
  if(!live)return null
  const lp=live.last_point
  const point=lp&&live.visible_total_points>live.total_points?lp:null
  const completedSets = live.completed_sets ?? []
  const { activeSet, setNumbers } = scoreColumns(completedSets.length,live.status)
  const scoreGrid = `minmax(300px, 1.7fr) 64px repeat(${setNumbers.length}, 64px) 94px`
  const changed = Object.keys(draft).length
  const isPaused = live.clock_paused === true
  const canCoach = canSubmitCoaching(live,connected)
  const submit=async()=>{
    if(!canCoach||!live.own_player_id||busy||request.current||!changed)return
    const token=generation.current
    const revision=live.revision
    const patch={...draft}
    request.current={matchId,token}
    setBusy(true);setMessage('')
    try {
      const {data,error}=await supabase.rpc('ace_live_coach_v1',{p_match_id:matchId,p_player_id:live.own_player_id,p_expected_revision:revision,p_patch:patch})
      if(error||!acceptedCoaching(data,revision,live.own_side))throw error??new Error('Coaching not accepted')
      if(generation.current!==token)return
      setDraft(old=>Object.fromEntries(Object.entries(old).filter(([k,v])=>patch[k]!==v)))
      setMessage('Tactics accepted for the next game.')
    }catch{
      if(generation.current===token)setMessage('Coaching window closed or connection failed. Your changes are retained; try again at the next window.')
    }finally{
      if(generation.current===token){request.current=null;setBusy(false)}
    }
  }
  const pointDescription = (e: Point) => `${names[e.df ? e.server : e.ue ? (1-e.winner) as 0|1 : e.winner]} ${e.ace?'ace':e.df?'double fault':e.ue?'unforced error':'winner'}`
  return <section className="tlg-ace-live-match" aria-label="Live match">
    <header className="tlg-replay-head">
      <div>
        <span>Live match</span>
        {matchLabel && <h2>{matchLabel}</h2>}
        <p>Point-by-point live tennis · coaching applies to the next game</p>
      </div>
      <strong className="live">{!connected ? 'RECONNECTING' : isPaused ? 'PAUSED' : live.status === 'settling' ? 'FINALIZING' : 'LIVE · 1× LOCKED'}</strong>
    </header>

    <div className="tlg-replay-score-table-wrap">
      <div className="tlg-replay-score-table" role="table" aria-label="Live score">
        <div className="tlg-replay-score-header" role="row" style={{gridTemplateColumns:scoreGrid}}>
          <span className="player-heading" role="columnheader">Player</span>
          <span title="Sets won" role="columnheader">R</span>
          {setNumbers.map(n=><span key={n} role="columnheader">S{n}</span>)}
          <span className="current-heading" role="columnheader">Current game</span>
        </div>
        {([0,1] as const).map(side=><div key={side} role="row" className="tlg-replay-score-row" style={{gridTemplateColumns:scoreGrid}}>
          <div role="cell" className="tlg-ace-player-cell">{identities[side]}</div>
          <strong role="cell" className="result-cell">{live.sets?.[side]??0}</strong>
          {setNumbers.map(n=><strong key={n} role="cell" className={`set-cell${n===activeSet?' active':''}`}>{n<=completedSets.length?completedSets[n-1]?.games?.[side]??'—':n===activeSet?live.games?.[side]??0:'—'}</strong>)}
          <strong role="cell" className="point-cell">{live.status==='settling'?'—':point?pointScore(point,side):'0'}</strong>
        </div>)}
      </div>
    </div>

    <div className="tlg-ace-live-summary">
      <span><strong>{live.visible_total_points??0}</strong> points played</span>
      <span>{!connected?'Connection interrupted · showing last received score':isPaused?'Game clock paused':'Real-time match · continues if you leave'}</span>
    </div>

    {live.own_side!=null?<section className="tlg-ace-coaching" aria-label="Live tactics">
      <header className="tlg-ace-coaching-header">
        <div><span>Match management</span><h3>Live tactics</h3><p>Choose your adjustments at any time and apply them during the next coaching window.</p></div>
        <strong className={`tlg-ace-window${canCoach?' open':''}`}>{!connected?'Reconnecting':isPaused?'Paused':live.status==='settling'?'Match finalizing':canCoach?'Coaching window open':'Waiting for next window'}</strong>
      </header>
      <div className="tlg-ace-tactic-grid">
        {Object.entries(options).map(([k,values])=><label key={k} className={`tlg-ace-tactic${draft[k]?' changed':''}`}>
          <span>{labels[k]}</span>
          <select disabled={busy||live.status==='settling'} value={draft[k]??''} onChange={e=>setDraft(old=>{const next={...old};if(e.target.value)next[k]=e.target.value;else delete next[k];return next})}>
            <option value="">Keep current</option>{values.map(v=><option key={v}>{v}</option>)}
          </select>
        </label>)}
      </div>
      <footer className="tlg-ace-coaching-footer">
        <div className="tlg-ace-coaching-message" role="status">{message||(changed?`${changed} adjustment${changed===1?'':'s'} selected`:'No tactical changes selected')}</div>
        <button type="button" className="tlg-ace-apply" disabled={!canCoach||busy||!changed} onClick={()=>void submit()}>{busy?'Applying…':!connected?'Reconnecting…':live.status==='settling'?'Match finalizing':canCoach?'Apply next-game tactics':'Waiting for coaching window'}</button>
      </footer>
    </section>:<div className="tlg-replay-lock-note"><strong>Spectator view</strong><span>Only the participating player can change tactics. The match continues automatically.</span></div>}

    <AceLiveInsights matchId={matchId} names={names} visiblePoints={live.visible_total_points} ownSide={connected?live.own_side:null} />

    <div className="tlg-replay-feed">
      <header><span>Point-by-point</span><strong>{lp?pointDescription(lp):'Live play'}</strong></header>
      <div className="tlg-ace-point-list" tabIndex={0} aria-label="Recent revealed points">
      {!(live.recent_points??[]).length?<div className="empty">Waiting for the first point…</div>:[...(live.recent_points??[])].reverse().map(e=><div key={e.number} className="point">
        <span>#{e.number}</span><strong>{pointDescription(e)}</strong><small>Set {e.set} · Game {e.game} · Points {pointScore(e,0)}–{pointScore(e,1)}</small>
      </div>)}
      </div>
    </div>
  </section>
}
