import React, { useState } from 'react'
import { createRoot } from 'react-dom/client'
import { MemoryRouter, Routes, Route, Link, useLocation, useNavigate, useParams } from 'react-router'
import i18n from 'i18next'
import { initReactI18next } from 'react-i18next'
import en from '../../src/i18n/locales/en'
import CalendarPage from '../../src/pages/dashboard/Calendar'
import { SelectionContext, useSelection, findEvent, manifest, snapshot, type Selection } from './native-preview-fixtures'
import logoManifest from './logo-manifest.json'
import { eventName, timeline, dateLabel, weekRange, seasonEvents } from './preview-model.mjs'
import '../../src/styles/tournament-detail.css'
import '../../src/styles/tournament-detail-v2.css'
import './native-preview.css'

const money = (value: number) => new Intl.NumberFormat('en-US', {style:'currency', currency:'USD', maximumFractionDigits:0}).format(value)
const logos = new Map(logoManifest.map(logo => [logo.slug, logo.logo_url]))
const calendarPath = '/game/calendar?tab=tournament-calendar&month=7'
function Details() {
  const { id = '' } = useParams()
  const selection = useSelection()
  const location = useLocation()
  const t = findEvent(id, selection)
  const back = location.state?.tournamentCalendarReturn || calendarPath
  if (!t) return <section><h2>Preview tournament not found</h2><Link to={calendarPath}>Back to calendar</Link></section>
  const c = snapshot.tiers[t.category_code]
  const dates = timeline(t, selection.season, selection.world, manifest, snapshot)
  const country = new Intl.DisplayNames(['en'],{type:'region'}).of(t.country_code)
  return <section className="preview-detail">
    <Link className="tlg-detail-back-link" to={back}>← {back === "/logos" ? "Back to tournament logos" : "Back to tournament calendar"}</Link>
    <div className="tlg-detail-panel preview-detail-logo-panel">
      <img className="preview-detail-logo" src={logos.get(t.slug)} alt={eventName(t)+" logo"}/>
      <span className="tlg-tournament-category-chip">{c.label}</span>
      <h1>{eventName(t)}</h1>
      <p>{t.city}, {country} · {selection.world} singles · Season {selection.season} · Week {t.season_week}</p>
      <p>{weekRange(t.season_week)} · {t.surface} / {t.environment}</p>
      <p><strong>{money(c.pool)}</strong> announced prize pool · {c.points} winner points</p>
    </div>
    <div className="tlg-detail-panel">
      <h2>Registration</h2>
      <div className="preview-grid">{[['Main draw',c.draw],['Qualifying capacity',c.qualifying],['Qualifier slots',c.qualifiers],['Direct entry',c.draw-c.qualifiers]].map(([label,value])=><article key={label}><span>{label}</span><strong>{value}</strong></article>)}</div>
      <p>Projected dates from frozen calendar waves. No player applications can be made in this preview.</p>
      <div className="preview-grid">{[['Applications open',dates.open],['Normal deadline',dates.close],['Late entry opens',dates.lateOpen],['Late entry closes',dates.lateClose],['Draw publication',dates.draw],['Tournament starts',dates.start]].map(([label,value])=><article key={label}><span>{label}</span><strong>{dateLabel(Number(value))}</strong></article>)}</div>
    </div>
    <div className="tlg-detail-panel">
      <h2>Prize money and rewards</h2>
      <div className="tlg-detail-rewards-table">
        <div className="tlg-detail-rewards-row tlg-detail-rewards-head"><span>Round</span><span>Finishers</span><span>Prize per player</span></div>
        {c.payouts.map(p=><div className="tlg-detail-rewards-row" key={p.label}><strong>{p.label}</strong><span>{p.count}</span><span>{money(p.amount)}</span></div>)}
      </div>
    </div>
  </section>
}

function LogoGallery() {
  const selection = useSelection()
  return <section className="preview-gallery"><h1>Tournament logos</h1>
    <p>Select any tournament to open its local detail page. Season 2 includes all 70.</p>
    <div className="preview-gallery-grid">{manifest.tournaments.filter(t => t.first_season <= selection.season).map(t =>
      <Link key={t.slug} to={'/game/tournaments/'+['preview',selection.world,selection.season,t.slug].join('-')} state={{tournamentCalendarReturn:'/logos'}}>
        <img src={logos.get(t.slug)} alt={eventName(t)+" logo"} loading="lazy"/>
        <strong>{eventName(t)}</strong><span>{t.country_code} · {snapshot.tiers[t.category_code].label}</span>
      </Link>)}</div>
  </section>
}

function Preview() {
  const [selection,setSelection] = useState<Selection>({season:2,world:'ATP'})
  const navigate = useNavigate()
  const location = useLocation()
  function update(next: Selection) {
    setSelection(next)
    if (!location.pathname.endsWith('/calendar') && location.pathname !== '/logos') navigate(calendarPath)
  }
  return <SelectionContext.Provider value={selection}>
    <header className="preview-banner"><strong>Tennis Legacy · Expansion 70</strong><span>Local fixture preview · no account or database connection</span></header>
    <main>
      <div className="preview-controls">
        <label>Season <select aria-label="Season" value={selection.season} onChange={e=>update({...selection,season:Number(e.target.value) as 1|2})}><option value="1">Season 1</option><option value="2">Season 2</option></select></label>
        <label>World <select aria-label="World" value={selection.world} onChange={e=>update({...selection,world:e.target.value as 'ATP'|'WTA'})}><option>ATP</option><option>WTA</option></select></label>
        <Link to={calendarPath}>Calendar</Link><Link to="/logos">All tournament logos</Link>
        <strong data-testid="season-count">{seasonEvents(manifest,selection.season).length} expansion tournaments · {selection.world}</strong>
      </div>
      <p className="preview-note">Native tournament calendar with proposed expansion events only. Existing tournaments are not included. Statuses are illustrative; all write actions are disabled.</p>
      <Routes>
        <Route path="/logos" element={<LogoGallery/>}/>
        <Route path="/game/calendar" element={<CalendarPage key={selection.season+'-'+selection.world}/>}/>
        <Route path="/game/tournaments/:id" element={<Details/>}/>
        <Route path="*" element={<Link to={calendarPath}>Open tournament calendar</Link>}/>
      </Routes>
    </main>
  </SelectionContext.Provider>
}
await i18n.use(initReactI18next).init({resources:{en:{translation:en}},lng:'en',fallbackLng:'en',interpolation:{escapeValue:false}})
createRoot(document.getElementById('root')!).render(<MemoryRouter initialEntries={[calendarPath]}><Preview/></MemoryRouter>)
