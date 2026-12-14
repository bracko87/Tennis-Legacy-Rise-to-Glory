import assert from 'node:assert/strict'
import { build } from 'esbuild'
import { mkdtemp, readFile, rm, writeFile } from 'node:fs/promises'
import { tmpdir } from 'node:os'
import { join, resolve } from 'node:path'
import { pathToFileURL } from 'node:url'
import { createServer } from 'node:http'

const packagePath = process.env.ACE_BROWSER_PLAYWRIGHT
if (!packagePath) throw Error('Use isolated pinned Playwright installation')
const { chromium } = await import(pathToFileURL(packagePath).href)
const repo = resolve(import.meta.dirname, '..')
const tmp = await mkdtemp(join(tmpdir(), 'unified-career-browser-'))
const event = '00000000-0000-4000-8000-000000000030'
const matchId = '00000000-0000-4000-8000-000000000050'
const tournament = { competition_id: event, tournament_name: 'Fixture Doubles', city: 'Fujairah', country_code: 'AE', category_code: 'challenger_100', surface: 'hard', season_week: 4, entry_status: 'active', draw_type: 'doubles', discipline: 'doubles' }
const match = { competition_id: event, match_id: matchId, tournament_name: 'Fixture Doubles', city: 'Fujairah', country_code: 'AE', round_label: 'Quarterfinal', season_week: 4, day: 4, scheduled_start_minute: 600, court_number: 2, status: 'scheduled', discipline: 'doubles', partner_name: 'Test Partner', opponent_team_name: 'Opponent One / Opponent Two' }
const activity = (day, source, note, type='tournament', id=event) => ({season:1,month:1,day,source,note,activity_type:type,reference_id:id})
const rows = [
 activity(26,'travel_plan','Travel to Fujairah','travel','travel-1'),
 activity(27,'doubles_tournament_confirmed','Fixture Doubles · Quarterfinal · 10:00'),
 activity(28,'tournament_confirmed','Fixture Singles'),
 activity(28,'doubles_tournament_confirmed','Fixture Doubles · Semifinal · 10:00'),
 activity(28,'travel_plan','Travel to Test City','travel','travel-2'),
 activity(28,'training_camp','Training camp','training_camp','camp-1'),
 activity(28,'home','Home','home','home-1'),
]
const source = `
import React, {useState} from 'react'
import {createRoot} from 'react-dom/client'
import {MemoryRouter} from 'react-router'
import i18n from './src/i18n/index'
import {NextTournamentCard} from './src/pages/dashboard/Overview'
import {SeasonCalendarView} from './src/pages/dashboard/Calendar'
import './src/styles/module-tabs-calendar.css'
const tournament=${JSON.stringify(tournament)},match=${JSON.stringify(match)}
window.fixture={calls:[],rows:${JSON.stringify(rows)},changeLanguage:l=>i18n.changeLanguage(l)}
function App(){const [discipline,setDiscipline]=useState('doubles');window.fixture.setDiscipline=setDiscipline;return <MemoryRouter><main><NextTournamentCard tournament={{...tournament,discipline}} match={match}/><SeasonCalendarView/></main></MemoryRouter>}
void i18n.changeLanguage('en').then(()=>createRoot(document.getElementById('root')).render(<App/>))
`
const localization = "export const useLocalization=()=>({localeTag:'en-GB',formatCurrency:(v,c)=>new Intl.NumberFormat('en-US',{style:'currency',currency:c,maximumFractionDigits:0}).format(v),formatNumber:v=>String(v),formatRealDate:()=> 'Fixture real time'})"
const clock = "const refresh=()=>{};const clock={loading:false,error:null,season:1,monthIndex:0,month:'January',day:21,totalGameSeconds:20*86400,speedMultiplier:6,refresh};export const useGameClock=()=>clock"
const supabase = `const channel={on(){return this},subscribe(){return this}};export const supabase={channel:()=>channel,removeChannel:async()=>{},rpc:async(name,args)=>{window.fixture.calls.push([name,args]);let data;switch(name){case 'get_player_calendar_activity_v1':data=window.fixture.rows;break;case 'get_calendar_transfer_options_v1':data=[];break;case 'get_tournament_doubles_hub_v1':data={core:{announced_team_prize_pool_usd:40600,winner_points:100,draw_size:16},my_team:{partner_name:'Test Partner'}};break;case 'get_tournament_doubles_draw_v1':data=[{match_id:'${matchId}',scheduled_season_week:4,scheduled_day:4,scheduled_start_minute:600,match_status:'scheduled'}];break;case 'get_tournament_detail_v1':data=[{season_number:1,winner_points:100,main_draw_capacity:32,environment:'outdoor'}];break;case 'get_tournament_rewards_v1':data={announced_prize_pool_usd:102000};break;default:throw Error('Unexpected RPC '+name)}return {data,error:null}}}`
const mocks = {
 '../../lib/supabase':supabase,
 '../../auth/AuthContext':"export const useAuth=()=>({player:{id:'fixture-player'}})",
 '../../hooks/useGameClock':clock,
 '../../i18n/LocalizationProvider':localization,
 '../../components/common/CountryFlag':"export default function CountryFlag(){return null}",
 '../../components/premium/PremiumSeasonPlanning':"export default function PremiumSeasonPlanning(){return null}",
}
let browser, server
try {
 await build({stdin:{contents:source,resolveDir:repo,loader:'tsx'},bundle:true,jsx:'automatic',outfile:join(tmp,'app.js'),format:'iife',external:['/mock/*','/marketing/*','https://*'],loader:{'.png':'dataurl','.webp':'dataurl','.woff2':'dataurl','.svg':'dataurl'},plugins:[{name:'fixture-only',setup(b){
  b.onResolve({filter:/.*/},a=>Object.hasOwn(mocks,a.path)?{path:a.path,namespace:'fixture'}:undefined)
  b.onLoad({filter:/.*/,namespace:'fixture'},a=>({contents:mocks[a.path],loader:'js'}))
  // Export the exact production components only inside this test bundle.
  b.onLoad({filter:/[\\/](Overview|Calendar)\.tsx$/},async a=>{
   const input=await readFile(a.path,'utf8')
   const slice=(start,end)=>{const a=input.indexOf(start),b=input.indexOf(end,a+start.length);assert(a>=0&&b>a,start+' / '+end);return input.slice(a,b)}
   // Exclude the unrelated full dashboard and its unrelated provider imports.
   // The components and helper bodies are taken verbatim from the source.
   const overview=a.path.endsWith('Overview.tsx')
   const imports=overview?`
import {CalendarDays,ChevronRight} from 'lucide-react'
import {useEffect,useState} from 'react'
import {useTranslation} from 'react-i18next'
import {Link} from 'react-router'
import CountryFlag from '../../components/common/CountryFlag'
import NextTournamentExtras,{NextDoublesTournamentExtras} from '../../components/dashboard/NextTournamentExtras'
import {useGameClock} from '../../hooks/useGameClock'
import {useLocalization} from '../../i18n/LocalizationProvider'
import {supabase} from '../../lib/supabase'
import {competitionWeekStartDayOfSeason,monthDayFromDayOfSeason} from '../../lib/competitionCalendar'
import '../../styles/overview-dashboard.css'
function EmptyCard(){return null}
`:`
import {CalendarDays,ChevronLeft,ChevronRight,Plane,Star} from 'lucide-react'
import {useEffect,useMemo,useState} from 'react'
import {useTranslation} from 'react-i18next'
import {Link} from 'react-router'
import {useAuth} from '../../auth/AuthContext'
import {calendarTravelCopy} from '../../lib/calendarTravelRescheduleI18n'
import PremiumSeasonPlanning from '../../components/premium/PremiumSeasonPlanning'
import {useGameClock} from '../../hooks/useGameClock'
import {MONTHS,WEEKDAYS,absoluteGameDay,competitionWeekRange,competitionWeeksForMonth,dayOfSeason,firstWeekdayIndex,isSeasonOpeningDay,monthDayFromDayOfSeason,weekdayForDate} from '../../lib/competitionCalendar'
import {supabase} from '../../lib/supabase'
import '../../styles/tournament-calendar.css'
import '../../styles/calendar-player-activity.css'
function CalendarTravelRescheduleDialog(){return null}
`
   const body=overview?[
     slice('const CATEGORY_LABELS:','type GameDay ='),
     slice('function categoryLabel(','function gameDate('),
     slice('function NextMatchCountdown(','function LatestResultCard(')
   ].join('\n').replace('function NextTournamentCard(','export function NextTournamentCard('):
     slice('const TOURNAMENT_RETURN_STORAGE_KEY','function TournamentCalendarView(').replace('function SeasonCalendarView(','export function SeasonCalendarView(')
   return {contents:imports+'\n'+body,loader:'tsx',resolveDir:resolve(a.path,'..')}
  })
 }}]})
 await writeFile(join(tmp,'index.html'),'<!doctype html><html lang="en"><meta name="viewport" content="width=device-width, initial-scale=1"><link rel="stylesheet" href="/app.css"><style>body{margin:0;font:14px Arial,sans-serif}main{max-width:100%;min-width:0;padding:8px;box-sizing:border-box}</style><div id="root"></div><script src="/app.js"></script></html>')
 server=createServer(async(req,res)=>{const file={'/':'index.html','/app.js':'app.js','/app.css':'app.css'}[req.url];if(!file){res.writeHead(404);res.end();return}try{res.setHeader('content-type',file.endsWith('.html')?'text/html':file.endsWith('.css')?'text/css':'application/javascript');res.end(await readFile(join(tmp,file)))}catch{res.writeHead(404);res.end()}})
 await new Promise((ok,fail)=>{server.once('error',fail);server.listen(0,'127.0.0.1',ok)})
 const origin='http://127.0.0.1:'+server.address().port
 browser=await chromium.launch({headless:true})
 const page=await browser.newPage({viewport:{width:1366,height:900}})
 const errors=[]
 page.on('pageerror',e=>{errors.push(e.message);console.error('BROWSER ERROR',e.message)})
 page.setDefaultTimeout(12000)
 await page.route('**/*',route=>route.request().url().startsWith(origin+'/')?route.continue():route.abort())
 await page.goto(origin)
 const card=page.locator('.tlg-overview-next-card')
 try { await card.getByText('$40,600',{exact:true}).waitFor() } catch(e) { console.error('Rendered text:',(await page.locator('body').innerText()).slice(0,2500),'RPCs:',await page.evaluate(()=>window.fixture?.calls)); throw e }
 assert.equal(await card.getByText('$102,000',{exact:true}).count(),0)
 assert.match(await card.innerText(),/Test Partner/)
 assert.match(await card.innerText(),/Opponent One \/ Opponent Two/)
 assert.match(await card.innerText(),/27 January/)
 assert.match(await card.innerText(),/10:00/)
 assert.match(await card.innerText(),/Court 2/)
 assert.equal(await card.locator('.tlg-overview-upcoming-match-box').getAttribute('href'),'/game/tournaments/'+event+'/doubles')
 const matchDay=page.locator('.tlg-calendar-day').filter({has:page.getByText('January 27',{exact:true})})
 await matchDay.getByText('Fixture Doubles · Quarterfinal · 10:00',{exact:true}).waitFor()
 assert.equal(await matchDay.getAttribute('href'),'/game/tournaments/'+event+'/doubles')
 const bothDay=page.locator('.tlg-calendar-day-both-disciplines')
 await bothDay.waitFor()
 assert.equal(await bothDay.locator('.tlg-calendar-player-activity').count(),5)
 assert.equal(await bothDay.locator('a[href="/game/tournaments/'+event+'"]').count(),1)
 assert.equal(await bothDay.locator('a[href="/game/tournaments/'+event+'/doubles"]').count(),1)
 for(const width of [1366,390]){
  await page.setViewportSize({width,height:900})
  assert(await bothDay.evaluate(el=>Array.from(el.querySelectorAll('.tlg-calendar-player-activity')).every(a=>a.getBoundingClientRect().bottom<=el.getBoundingClientRect().bottom+1)))
 }
 await page.evaluate(()=>window.fixture.setDiscipline('both'))
 await card.getByText('$102,000',{exact:true}).waitFor()
 assert.match(await card.innerText(),/Singles & Doubles/)
 assert.equal(await card.locator('.tlg-overview-next-actions a[href="/game/tournaments/'+event+'"]').count(),1)
 assert.equal(await card.locator('.tlg-overview-next-actions a[href="/game/tournaments/'+event+'/doubles"]').count(),1)
 assert.deepEqual(errors,[])
 console.log('PASS: actual React overview and calendar; desktop/mobile stacked days, doubles facts and match links; mock RPCs, no production network')
} finally {await browser?.close();if(server)await new Promise(ok=>server.close(ok));await rm(tmp,{recursive:true,force:true})}
