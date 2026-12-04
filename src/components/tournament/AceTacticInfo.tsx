import { useEffect, useId, useRef, useState, type ReactNode } from 'react'
import { Info } from 'lucide-react'
import { Link } from 'react-router'
import { getLiveTacticsGuide, type TacticalKey } from '../../content/liveTacticsGuide'
import { liveMatchText } from '../../content/liveMatchCopy'

export const TACTICS_INFO_HOLD_MS = 3000

// Read-only disclosure; opening it never changes a draft or sends a command.
export default function AceTacticInfo({ locale, groupKey, selectId, children }: { locale:string; groupKey:TacticalKey; selectId:string; children:ReactNode }) {
  const guide=getLiveTacticsGuide(locale)
  const group=guide.groups.find(g=>g.key===groupKey)!
  const tr=(key:string)=>liveMatchText(locale,key)
  const [open,setOpen]=useState(false)
  const [holding,setHolding]=useState(false)
  const timer=useRef<number|null>(null)
  const openedByHold=useRef(false)
  const id=useId()
  function cancel(){
    if(timer.current!==null){window.clearTimeout(timer.current);timer.current=null}
    setHolding(false)
  }
  useEffect(()=>{
    const onVisibility=()=>{if(document.hidden)cancel()}
    window.addEventListener('blur',cancel)
    document.addEventListener('visibilitychange',onVisibility)
    return()=>{if(timer.current!==null)window.clearTimeout(timer.current);window.removeEventListener('blur',cancel);document.removeEventListener('visibilitychange',onVisibility)}
  },[])
  return <>
    <div className="tlg-ace-tactic-heading"><label htmlFor={selectId}>{group.label}</label>
    <button className="tlg-ace-tactic-info" type="button" aria-expanded={open} aria-controls={open?id:undefined} title={tr(open?'Hide tactical information':'Hold for 3 seconds to see tactical effects')} aria-label={group.label+': '+tr(open?'Hide tactical information':'Hold for 3 seconds to see tactical effects')}
      data-holding={holding}
      onPointerDown={e=>{
        if(e.button!==0||!e.isPrimary)return
        openedByHold.current=false
        if(open)return
        cancel()
        setHolding(true)
        e.currentTarget.setPointerCapture(e.pointerId)
        timer.current=window.setTimeout(()=>{timer.current=null;openedByHold.current=true;setHolding(false);setOpen(true)},TACTICS_INFO_HOLD_MS)
      }}
      onPointerMove={e=>{if(timer.current!==null){const r=e.currentTarget.getBoundingClientRect();if(e.clientX<r.left||e.clientX>r.right||e.clientY<r.top||e.clientY>r.bottom)cancel()}}}
      onPointerUp={cancel} onPointerCancel={cancel} onLostPointerCapture={cancel} onBlur={cancel}
      onContextMenu={e=>e.preventDefault()}
      onClick={e=>{if(openedByHold.current&&e.detail!==0){openedByHold.current=false;return} if(open||e.detail===0){cancel();setOpen(v=>!v)}}}
      onKeyDown={e=>{if(e.key==='Escape'){cancel();setOpen(false)}}}>
      <Info size={16} aria-hidden="true"/><span className="tlg-ace-hold-progress" aria-hidden="true"/>
    </button></div>
    {children}
    {open&&<div id={id} className="tlg-ace-tactic-details">
      <div className="tlg-ace-tactic-details-head"><strong>{group.label} · {tr('Tactical effects')}</strong><button type="button" onClick={()=>{cancel();setOpen(false)}} aria-label={tr('Hide tactical information')}>×</button></div>
      {group.entries.map(entry=><article key={entry.value}>
        <strong>{entry.label}</strong>
        <p><b className="positive">+ {guide.positive}:</b> {entry.positive}</p>
        <p><b className="negative">− {guide.negative}:</b> {entry.negative}</p>
        <p><b>{guide.fact}:</b> {entry.fact}</p>
      </article>)}
      <Link to="/game/manual/matches" target="_blank" rel="noopener noreferrer">{tr('Read full manual')}</Link>
    </div>}
  </>
}
