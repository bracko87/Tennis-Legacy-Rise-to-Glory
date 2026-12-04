import { useEffect, useState } from 'react'
import { supabase } from '../../lib/supabase'
import { useLocalization } from '../../i18n/LocalizationProvider'
import { liveMatchText } from '../../content/liveMatchCopy'
import { visibleAnalysis, authorizedPeople } from './ace-live-ui-state.mjs'

type Band = { min: number; max: number }
type Person = { visibility: 'own'|'observed'|'scouted'; skills: Record<string,number|Band>; fatigue?: number; fatigue_label?: string; fatigue_range?: Band|null; focus?: number; confidence?: number; focus_range?: Band|null; confidence_range?: Band|null; scouting_confidence?: number|null; preparation_hours?: number|null }
type Stats = { points:number; aces:number; double_faults:number; winners:number; unforced_errors:number; first_serves_in:number; service_points:number; first_serve_points_won:number; second_serve_points_won:number; break_points_won:number; break_points_total:number }
type Insights = { status:string; visible_points:number; stats?:[Stats,Stats]; players?:Person[] }
const skills = [['serve','Serve'],['forehand','Forehand'],['backhand','Backhand'],['return_skill','Return'],['volley','Volley'],['slice','Slice'],['drop_shot','Drop shot'],['lob','Lob'],['smash','Smash'],['fitness','Fitness'],['stamina','Stamina'],['recovery','Recovery'],['movement','Movement']]
const clamp = (n: number) => Math.max(0, Math.min(100, n))
const observedFatigue: Record<string, Band> = {
  'Fresh': { min: 0, max: 35 },
  'Moderate fatigue': { min: 35, max: 65 },
  'High fatigue': { min: 65, max: 100 },
}

function AttributeBar({ value, person, side, label, fatigue = false }: {
  value: number | Band | null | undefined; person: Person; side: 0 | 1; label: string; fatigue?: boolean
}) {
  const {locale}=useLocalization()
  const tr=(key:string)=>liveMatchText(locale,key)
  // Exact opponent attributes require the server-authorized analyst view.
  const own = person.visibility === 'own'
  const exact = (own || person.visibility === 'scouted') && typeof value === 'number' && Number.isFinite(value)
  const estimate = !own && value != null && typeof value === 'object'
    && Number.isFinite(value.min) && Number.isFinite(value.max) && value.max > value.min
  const allowed = exact || estimate
  const low = exact ? 0 : estimate ? clamp(value.min) : 0
  const high = exact ? clamp(value) : estimate ? clamp(value.max) : 0
  const description = !allowed ? tr('Not available') : exact ? `${tr(own ? 'Own value' : 'Analyst report')}: ${value}` : `${tr('Estimated range')}: ${low}–${high}`
  return <div className={`tlg-ace-attribute-bar ${side === 0 ? 'left' : 'right'} ${fatigue ? 'fatigue' : 'skill'} ${allowed ? exact ? 'exact' : 'estimated' : 'hidden'}`}
    role="img" aria-label={`${tr(label)}: ${description}`} title={`${tr(label)}: ${description}`}>
    {allowed ? <span className="tlg-ace-attribute-fill" style={{ insetInlineStart: `${low}%`, width: `${Math.max(0, high-low)}%` }} /> : <span className="tlg-ace-attribute-hidden">—</span>}
  </div>
}

function ConditionBar({ person, field, side }: { person: Person; field: 'fatigue'|'focus'|'confidence'; side: 0|1 }) {
  const value = person.visibility === 'own' || person.visibility === 'scouted' ? person[field] ?? person[`${field}_range`]
    : field === 'fatigue' ? person.fatigue_range ?? observedFatigue[person.fatigue_label ?? ''] : person[`${field}_range`]
  return <AttributeBar value={value} person={person} side={side} label={field==='fatigue'?'Fatigue':field==='focus'?'Focus':'Confidence'} fatigue={field==='fatigue'} />
}
const pct = (n:number,d:number) => d ? `${Math.round(n/d*100)}% (${n}/${d})` : '—'
const rows: [string,(s:Stats)=>string][] = [
 ['Points won',s=>String(s.points)],['Aces',s=>String(s.aces)],['Double faults',s=>String(s.double_faults)],['Winners',s=>String(s.winners)],['Unforced errors',s=>String(s.unforced_errors)],
 ['First serves in',s=>pct(s.first_serves_in,s.service_points)],['First-serve points won',s=>pct(s.first_serve_points_won,s.first_serves_in)],['Second-serve points won',s=>pct(s.second_serve_points_won,s.service_points-s.first_serves_in)],['Break points converted',s=>pct(s.break_points_won,s.break_points_total)],
]
export default function AceLiveInsights({matchId,names,visiblePoints,ownSide}:{matchId:string;names:[string,string];visiblePoints:number;ownSide:number|null}) {
 const {locale}=useLocalization()
 const tr=(key:string)=>liveMatchText(locale,key)
 const [data,setData]=useState<Insights|null>(null)
 const [failed,setFailed]=useState(false)
 const [showSkills,setShowSkills]=useState(true)
 useEffect(()=>{
   let cancelled=false,timer=0
   setData(null);setFailed(false)
   async function load(){
     try {
       const r=await supabase.rpc('ace_live_insights_v1',{p_match_id:matchId})
       if(cancelled)return
       if(r.error){setFailed(true)}else{setFailed(false);setData(r.data as Insights)}
     }catch{if(!cancelled)setFailed(true)}
     if(!cancelled)timer=window.setTimeout(()=>void load(),2500)
   }
   void load()
   return()=>{cancelled=true;window.clearTimeout(timer)}
 },[matchId])
 // An independently fetched response can be ahead of the scoreboard; do not show it until the scoreboard catches up.
 const info=visibleAnalysis(data,visiblePoints) as Insights|null
 const people=authorizedPeople(info,ownSide) as Person[]|null
 return <section className="tlg-ace-insights" aria-label={tr("Live match statistics and player condition")}>
   <div className="tlg-ace-insights-head"><div><span>{tr("MATCH ANALYSIS")}</span><h3>{tr('Live statistics & player condition')}</h3></div>{info&&<small>{failed?tr('Last available analysis')+' · ':''}{tr('Revealed points')}: {info.visible_points}</small>}</div>
   {!info?<p className="tlg-ace-insights-empty">{tr(failed?'Live analysis unavailable. Retrying…':'Loading live analysis…')}</p>:<>
   <div className="tlg-ace-analysis-grid">
     <div className="tlg-ace-analysis-panel">
       <h4>{tr("Match statistics")}</h4>
       <table><thead><tr><th>{names[0]}</th><th>{tr("Statistic")}</th><th>{names[1]}</th></tr></thead><tbody>
       {rows.map(([label,read])=><tr key={label}><td>{read(info.stats![0])}</td><th scope="row">{tr(label)}</th><td>{read(info.stats![1])}</td></tr>)}
       </tbody></table>
     </div>
     {people&&<div className="tlg-ace-analysis-panel">
       <h4>{tr("Player condition")}</h4>
       <table><thead><tr><th>{names[0]}</th><th>{tr("Condition")}</th><th>{names[1]}</th></tr></thead><tbody>
       {(['fatigue','focus','confidence'] as const).map(field=><tr key={field}><td><ConditionBar person={people[0]} field={field} side={0}/></td><th scope="row">{tr(field==='fatigue'?'Fatigue':field==='focus'?'Focus':'Confidence')}</th><td><ConditionBar person={people[1]} field={field} side={1}/></td></tr>)}
       </tbody></table>
       <p>{tr("Longer fatigue bars mean more tiredness. Solid bars show exact values (your player or an analyst report); striped bands show approximate ranges. Hover over a bar to see its value. Unavailable information is marked with a dash.")}</p>
       <button className="tlg-ace-insights-toggle" type="button" aria-expanded={showSkills} onClick={()=>setShowSkills(v=>!v)}>{tr(showSkills?'Hide skill comparison':'Show skill comparison')}</button>
       {showSkills&&<><table><thead><tr><th>{names[0]}</th><th>{tr("Match-start skills")}</th><th>{names[1]}</th></tr></thead><tbody>
       {skills.map(([key,label])=><tr key={key}><td><AttributeBar value={people[0].skills[key]} person={people[0]} side={0} label={label}/></td><th scope="row">{tr(label)}</th><td><AttributeBar value={people[1].skills[key]} person={people[1]} side={1} label={label}/></td></tr>)}
       </tbody></table><p>{tr(people.some(p=>p.visibility==='scouted')?'Performance Analyst report: exact opponent ratings.':'Opponent skill estimates are approximate. Hire a Performance Analyst to unlock exact ratings.')}</p></>}
     </div>}
   </div></>}
 </section>
}
