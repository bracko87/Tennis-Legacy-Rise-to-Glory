import { useEffect, useRef, useState, type ReactNode } from 'react'
import '../../styles/ace-live-match.css'
import { supabase } from '../../lib/supabase'
import { useLocalization } from '../../i18n/LocalizationProvider'
import { getLiveTacticsGuide } from '../../content/liveTacticsGuide'
import { liveMatchText } from '../../content/liveMatchCopy'
import AceTacticInfo from './AceTacticInfo'
import AceLiveInsights from './AceLiveInsights'
import { canSubmitCoaching, acceptedCoaching, scoreColumns, servingSide } from './ace-live-ui-state.mjs'

type Point = { number: number; winner: 0 | 1; server: 0 | 1; points: [number, number]; tiebreak: boolean; ace: boolean; df: boolean; ue: boolean; game: number; set: number }
type Live = { status: 'active' | 'settling' | 'complete' | 'unavailable'; revision: number; sets: [number, number]; games: [number, number]; completed_sets?: { games: [number, number] }[]; total_points: number; visible_total_points: number; recent_points: Point[]; last_point: Point | null; own_side: number | null; own_player_id: string | null; coaching_open: boolean; clock_paused?: boolean; next_at?: string | null }
function pointScore(p: Point, side: 0 | 1) { const a=p.points[side],b=p.points[1-side]; return p.tiebreak ? String(a) : a>=4 ? (a>b?'AD':'40') : (['0','15','30','40'][a] ?? '40') }
export default function AceLivePanel({matchId, names, identities, matchLabel, onActive}: {
  matchId: string; names: [string, string]; identities: [ReactNode, ReactNode]; matchLabel?: string; onActive: (active:boolean)=>void
}) {
  const {locale}=useLocalization()
  const tr=(key:string)=>liveMatchText(locale,key)
  const guide=getLiveTacticsGuide(locale)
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
  const serverSide = servingSide(live,connected)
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
  const pointDescription = (e: Point) => `${names[e.df ? e.server : e.ue ? (1-e.winner) as 0|1 : e.winner]} ${e.ace?tr("ace"):e.df?tr("double fault"):e.ue?tr("unforced error"):tr("winner")}`
  return <section className="tlg-ace-live-match" aria-label={tr("Live match")}>
    <header className="tlg-replay-head">
      <div>
        <span>{tr("Live match")}</span>
        {matchLabel && <h2>{matchLabel}</h2>}
        <p>{tr("Point-by-point live tennis · coaching applies to the next game")}</p>
      </div>
      <strong className="live">{!connected ? tr("RECONNECTING") : isPaused ? tr("PAUSED") : live.status === 'settling' ? tr("FINALIZING") : tr("LIVE · 1× LOCKED")}</strong>
    </header>

    <div className="tlg-replay-score-table-wrap">
      <div className="tlg-replay-score-table" role="table" aria-label={tr("Live score")}>
        <div className="tlg-replay-score-header" role="row" style={{gridTemplateColumns:scoreGrid}}>
          <span className="player-heading" role="columnheader">{tr("Player")}</span>
          <span title={tr("Sets won")} role="columnheader">R</span>
          {setNumbers.map(n=><span key={n} role="columnheader">S{n}</span>)}
          <span className="current-heading" role="columnheader">{tr("Current game")}</span>
        </div>
        {([0,1] as const).map(side=><div key={side} role="row" className="tlg-replay-score-row" style={{gridTemplateColumns:scoreGrid}}>
          <div role="cell" className="tlg-ace-player-cell">
            {identities[side]}
            <span className="tlg-ace-server-slot">{serverSide===side && <span className="tlg-ace-server-indicator" role="img" aria-label={tr("Serving")} title={tr("Serving")}>
              <svg aria-hidden="true" viewBox="0 0 20 20" width="18" height="18" fill="none">
                <circle cx="10" cy="10" r="8.5" fill="#b9dd45" stroke="#64841e" />
                <path d="M5 3.2C9 6.7 9 13.3 5 16.8M15 3.2C11 6.7 11 13.3 15 16.8" stroke="#fff" strokeWidth="1.4" strokeLinecap="round" />
              </svg>
            </span>}</span>
          </div>
          <strong role="cell" className="result-cell">{live.sets?.[side]??0}</strong>
          {setNumbers.map(n=><strong key={n} role="cell" className={`set-cell${n===activeSet?' active':''}`}>{n<=completedSets.length?completedSets[n-1]?.games?.[side]??'—':n===activeSet?live.games?.[side]??0:'—'}</strong>)}
          <strong role="cell" className="point-cell">{live.status==='settling'?'—':point?pointScore(point,side):'0'}</strong>
        </div>)}
      </div>
    </div>

    <div className="tlg-ace-live-summary">
      <span><strong>{live.visible_total_points??0}</strong> {tr('points played')}</span>
      <span>{!connected?tr("Connection interrupted · showing last received score"):isPaused?tr("Game clock paused"):tr("Real-time match · continues if you leave")}</span>
    </div>

    {live.own_side!=null?<section className="tlg-ace-coaching" aria-label={tr("Live tactics")}>
      <header className="tlg-ace-coaching-header">
        <div><span>{tr("Match management")}</span><h3>{tr("Live tactics")}</h3><p>{tr("Choose your adjustments at any time and apply them during the next coaching window.")}</p></div>
        <strong className={`tlg-ace-window${canCoach?' open':''}`}>{!connected?tr("Reconnecting"):isPaused?tr("Paused"):live.status==='settling'?tr("Match finalizing"):canCoach?tr("Coaching window open"):tr("Waiting for next window")}</strong>
        <AceTacticInfo key={matchId} locale={locale}/>
      </header>
      <div className="tlg-ace-tactic-grid">
        {guide.groups.map(group=><div key={group.key} className={`tlg-ace-tactic${draft[group.key]?' changed':''}`}>
          <label htmlFor={`ace-${matchId}-${group.key}`} className="tlg-ace-tactic-heading">{group.label}</label>
          <select id={`ace-${matchId}-${group.key}`} disabled={busy||live.status==='settling'} value={draft[group.key]??''} onChange={e=>setDraft(old=>{const next={...old};if(e.target.value)next[group.key]=e.target.value;else delete next[group.key];return next})}>
            <option value="">{tr('Keep current')}</option>{group.entries.map(v=><option key={v.value} value={v.value}>{v.label}</option>)}
          </select>
        </div>)}
      </div>
      <footer className="tlg-ace-coaching-footer">
        <div className="tlg-ace-coaching-message" role="status">{(message?tr(message):'')||(changed?`${changed} ${tr('adjustment(s) selected')}`:tr("No tactical changes selected"))}</div>
        <button type="button" className="tlg-ace-apply" disabled={!canCoach||busy||!changed} onClick={()=>void submit()}>{busy?tr("Applying…"):!connected?tr("Reconnecting…"):live.status==='settling'?tr("Match finalizing"):canCoach?tr("Apply next-game tactics"):tr("Waiting for coaching window")}</button>
      </footer>
    </section>:<div className="tlg-replay-lock-note"><strong>{tr("Spectator view")}</strong><span>{tr("Only the participating player can change tactics. The match continues automatically.")}</span></div>}

    <AceLiveInsights matchId={matchId} names={names} visiblePoints={live.visible_total_points} ownSide={connected?live.own_side:null} />

    <div className="tlg-replay-feed">
      <header><span>{tr("Point-by-point")}</span><strong>{lp?pointDescription(lp):tr("Live play")}</strong></header>
      <div className="tlg-ace-point-list" tabIndex={0} aria-label={tr("Recent revealed points")}>
      {!(live.recent_points??[]).length?<div className="empty">{tr("Waiting for the first point…")}</div>:[...(live.recent_points??[])].reverse().map(e=><div key={e.number} className="point">
        <span>#{e.number}</span><strong>{pointDescription(e)}</strong><small>{tr('Set')} {e.set} · {tr('Game')} {e.game} · {tr('Points')} {pointScore(e,0)}–{pointScore(e,1)}</small>
      </div>)}
      </div>
    </div>
  </section>
}
