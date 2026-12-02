import { useEffect, useState } from 'react'
import { supabase } from '../../lib/supabase'

type Band = { min: number; max: number }
type Person = { visibility: 'own'|'observed'|'scouted'; skills: Record<string,number|Band>; fatigue?: number; fatigue_label?: string; fatigue_range?: Band|null; focus?: number; confidence?: number; scouting_confidence?: number|null; preparation_hours?: number|null }
type Stats = { points:number; aces:number; double_faults:number; winners:number; unforced_errors:number; first_serves_in:number; service_points:number; first_serve_points_won:number; second_serve_points_won:number; break_points_won:number; break_points_total:number }
type Insights = { status:string; visible_points:number; stats?:[Stats,Stats]; players?:Person[] }
const skills = [['serve','Serve'],['forehand','Forehand'],['backhand','Backhand'],['return_skill','Return'],['volley','Volley'],['slice','Slice'],['drop_shot','Drop shot'],['lob','Lob'],['smash','Smash'],['fitness','Fitness'],['stamina','Stamina'],['recovery','Recovery'],['movement','Movement']]
const format = (v:number|Band|null|undefined) => v == null ? '—' : typeof v === 'number' ? String(v) : `${v.min}–${v.max}`
const pct = (n:number,d:number) => d ? `${Math.round(n/d*100)}% (${n}/${d})` : '—'
const rows: [string,(s:Stats)=>string][] = [
 ['Points won',s=>String(s.points)],['Aces',s=>String(s.aces)],['Double faults',s=>String(s.double_faults)],['Winners',s=>String(s.winners)],['Unforced errors',s=>String(s.unforced_errors)],
 ['First serves in',s=>pct(s.first_serves_in,s.service_points)],['First-serve points won',s=>pct(s.first_serve_points_won,s.first_serves_in)],['Second-serve points won',s=>pct(s.second_serve_points_won,s.service_points-s.first_serves_in)],['Break points converted',s=>pct(s.break_points_won,s.break_points_total)],
]
export default function AceLiveInsights({matchId,names,visiblePoints,ownSide}:{matchId:string;names:[string,string];visiblePoints:number;ownSide:number|null}) {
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
 const info=data&&data.visible_points<=visiblePoints&&data.stats?.length===2?data:null
 const people=ownSide!=null&&info?.players?.length===2?info.players:null
 return <section className="tlg-ace-insights" aria-label="Live match statistics and player condition">
   <div className="tlg-ace-insights-head"><div><span>MATCH ANALYSIS</span><h3>Live statistics &amp; player condition</h3></div>{info&&<small>After {info.visible_points} revealed points</small>}</div>
   {!info?<p className="tlg-ace-insights-empty">{failed?'Live analysis unavailable. Retrying…':'Loading live analysis…'}</p>:<>
   <div className="tlg-ace-analysis-grid">
     <div className="tlg-ace-analysis-panel">
       <h4>Match statistics</h4>
       <table><thead><tr><th>{names[0]}</th><th>Statistic</th><th>{names[1]}</th></tr></thead><tbody>
       {rows.map(([label,read])=><tr key={label}><td>{read(info.stats![0])}</td><th scope="row">{label}</th><td>{read(info.stats![1])}</td></tr>)}
       </tbody></table>
     </div>
     {people&&<div className="tlg-ace-analysis-panel">
       <h4>Player condition</h4>
       <table><thead><tr><th>{names[0]}</th><th>Condition</th><th>{names[1]}</th></tr></thead><tbody>
       <tr><td>{people[0].visibility==='own'?format(people[0].fatigue):people[0].fatigue_range?format(people[0].fatigue_range):people[0].fatigue_label??'—'}</td><th scope="row">Fatigue / 100</th><td>{people[1].visibility==='own'?format(people[1].fatigue):people[1].fatigue_range?format(people[1].fatigue_range):people[1].fatigue_label??'—'}</td></tr>
       <tr><td>{format(people[0].focus)}</td><th scope="row">Focus</th><td>{format(people[1].focus)}</td></tr>
       <tr><td>{format(people[0].confidence)}</td><th scope="row">Confidence</th><td>{format(people[1].confidence)}</td></tr>
       </tbody></table>
       <p>Own condition reflects the last revealed point. Opponent fatigue is an observation or scouting estimate; private mental values are hidden.</p>
       <button className="tlg-ace-insights-toggle" type="button" aria-expanded={showSkills} onClick={()=>setShowSkills(v=>!v)}>{showSkills?'Hide':'Show'} skill comparison</button>
       {showSkills&&<><table><thead><tr><th>{names[0]}</th><th>Match-start skills</th><th>{names[1]}</th></tr></thead><tbody>
       {skills.map(([key,label])=><tr key={key}><td>{format(people[0].skills[key])}</td><th scope="row">{label}</th><td>{format(people[1].skills[key])}</td></tr>)}
       </tbody></table><p>{people.some(p=>p.visibility==='scouted')?`Opponent scouting confidence: ${people.find(p=>p.visibility==='scouted')?.scouting_confidence??'—'}%. Estimated skill bands, not exact ratings.`:'Hire a Performance Analyst to unlock estimated opponent skills. Exact opponent attributes are hidden.'}</p></>}
     </div>}
   </div></>}
 </section>
}
