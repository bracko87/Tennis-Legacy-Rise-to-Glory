import assert from 'node:assert/strict';
import {build} from 'esbuild';
import {mkdtemp,readFile,rm,writeFile} from 'node:fs/promises';
import {tmpdir} from 'node:os';
import {join,resolve} from 'node:path';
import {pathToFileURL} from 'node:url';
import {createServer} from 'node:http';
import engine from './engine.cjs';
const packagePath=process.env.ACE_BROWSER_PLAYWRIGHT;
if(!packagePath)throw Error('Use isolated pinned Playwright installation');
const {chromium}=await import(pathToFileURL(packagePath).href);
const repo=resolve(import.meta.dirname,'../..');
const tmp=await mkdtemp(join(tmpdir(),'ace-doubles-browser-'));
const players=['a','b','c','d'].map(id=>({id,serve:60,return:60,rally:60,net:60}));
const rules={firstServer:0,noAd:true,decidingSet:'matchTiebreak',decidingReceiver:[0,1]};
const r=engine.simulateDoubles({teams:[players.slice(0,2),players.slice(2)],seed:8,rules});
const match={match_id:'m',match_status:'completed',discipline:'doubles',round_number:1,round_label:'Semifinal',match_number:1,bracket_size:4,scheduled_season_week:3,scheduled_day:1,scheduled_start_minute:600,court_number:1,schedule_reason:'standard',team1_id:'t1',team2_id:'t2',winner_team_id:r.winnerTeam?'t2':'t1',team1_player1_id:'a',team1_player2_id:'b',team2_player1_id:'c',team2_player2_id:'d',team1_player1_first_name:'Anna',team1_player1_last_name:'Fixture',team1_player2_first_name:'Bella',team1_player2_last_name:'Fixture',team2_player1_first_name:'Clara',team2_player1_last_name:'Fixture',team2_player2_first_name:'Diana',team2_player2_last_name:'Fixture',set_scores:r.scores};
const archive={match_id:'m',version:r.version,rules,scores:r.scores,events:r.events};
const keys=['title','team','result','noScore','loadingReplay','noReplay','close','teamStats','totalPoints','statistic','playerStats','hideReplay','replay','historical','games','points','ready','position','restart','pause','play','nextPoint','speed','metric.aces','metric.doubleFaults','metric.firstServesIn','metric.firstServePointsWon','metric.secondServePointsWon','metric.returnPointsWon','metric.winners','metric.forcedErrors','metric.unforcedErrors','metric.breakPointsConverted','metric.breakPointsSaved','metric.netPointsWon','metric.serviceGamesHeld','outcome.ace','outcome.doubleFault','outcome.winner','outcome.forcedError','outcome.unforcedError'];
const source=`
import React,{useState} from 'react';
import {createRoot} from 'react-dom/client';
import {MemoryRouter} from 'react-router';
import i18n,{SUPPORTED_LOCALES} from './src/i18n/index';
import {DoublesPublishedDrawTree,DoublesMatchDetails} from './src/pages/dashboard/TournamentDoubles';
const m=${JSON.stringify(match)},archive=${JSON.stringify(archive)};
const matches=[m,{...m,match_id:'legacy',match_number:2,set_scores:undefined},{...m,match_id:'future',round_number:2,round_label:'Final',match_status:'scheduled',match_number:1,winner_team_id:null}];
window.fixture={calls:[],archive,locales:SUPPORTED_LOCALES,change:l=>i18n.changeLanguage(l),resource:(l,k)=>i18n.getResource(l,'translation',k),t:k=>i18n.t(k)};
function App(){const [selected,setSelected]=useState(null);return <main><DoublesPublishedDrawTree matches={matches} teams={[]} currentPlayerId="a" onOpenMatch={setSelected}/><DoublesMatchDetails match={matches.find(m=>m.match_id===selected)} draw={matches} onClose={()=>setSelected(null)}/></main>}
void i18n.changeLanguage('en').then(()=>createRoot(document.getElementById('root')).render(<MemoryRouter><App/></MemoryRouter>));
`;
const mocks={
 '../../lib/supabase':"export const supabase={rpc:async(name,args)=>{window.fixture.calls.push([name,args]);if(name==='get_player_profile_v2')return {data:null,error:null};if(name!=='get_completed_doubles_replay_v1')throw Error('Unexpected RPC '+name);await new Promise(r=>setTimeout(r,25));return {data:args.p_match_id==='m'?window.fixture.archive:null,error:null}}}",
 '../../auth/AuthContext':"export const useAuth=()=>({player:null})",
 '../../i18n/LocalizationProvider':"export const useLocalization=()=>({})",
 '../../components/layout/GameLayout':"export default function GameLayout({children}){return children}",
 '../../components/tournament/DoublesMatchTacticPanel':"export default function DoublesMatchTacticPanel(){return null}",
 '../../components/common/CountryFlag':"export default function CountryFlag(){return null}",
 '../../hooks/usePlayerAvatarUrl':"export default function usePlayerAvatarUrl(){return null}"
};
let browser,server;
try{
 await build({stdin:{contents:source,resolveDir:repo,loader:'tsx'},bundle:true,jsx:'automatic',outfile:join(tmp,'app.js'),format:'iife',external:['/mock/*','/marketing/*','https://*'],loader:{'.png':'dataurl','.webp':'dataurl','.woff2':'dataurl','.svg':'dataurl'},plugins:[{name:'fixture-only',setup(b){b.onResolve({filter:/.*/},a=>Object.hasOwn(mocks,a.path)?{path:a.path,namespace:'fixture'}:undefined);b.onLoad({filter:/.*/,namespace:'fixture'},a=>({contents:mocks[a.path],loader:'js'}));}}]});
 await writeFile(join(tmp,'index.html'),'<!doctype html><html lang="en"><meta name="viewport" content="width=device-width, initial-scale=1"><link rel="stylesheet" href="/app.css"><style>body{margin:0;font:14px Arial,sans-serif}main{max-width:100%;min-width:0;padding:8px;box-sizing:border-box}</style><div id="root"></div><script src="/app.js"></script></html>');
 server=createServer(async(req,res)=>{const files={'/':'index.html','/app.js':'app.js','/app.css':'app.css'};const file=files[req.url];if(!file){res.writeHead(404);res.end();return;}try{res.setHeader('content-type',file.endsWith('.html')?'text/html':file.endsWith('.css')?'text/css':'application/javascript');res.end(await readFile(join(tmp,file)));}catch{res.writeHead(404);res.end();}});
 await new Promise((ok,fail)=>{server.once('error',fail);server.listen(0,'127.0.0.1',ok)});
 const origin='http://127.0.0.1:'+server.address().port;
 browser=await chromium.launch({headless:true});
 const page=await browser.newPage({viewport:{width:1366,height:900}});
 const errors=[];page.on('pageerror',e=>{errors.push(e.message);console.error('BROWSER ERROR',e.message)});
 await page.route('**/*',route=>route.request().url().startsWith(origin+'/')?route.continue():route.abort());
 await page.goto(origin);await page.locator('.tlg-doubles-tree-open').first().waitFor();
 const locales=await page.evaluate(()=>window.fixture.locales);
 assert.deepEqual(locales,['en','sr','de','es','it','fr','ru','pt']);
 const fullKeys=keys.map(k=>'tournamentDoublesPage.matchDetails.'+k);
 for(const locale of locales){const missing=await page.evaluate(({locale,fullKeys})=>fullKeys.filter(k=>typeof window.fixture.resource(locale,k)!=='string'||!window.fixture.resource(locale,k).trim()),{locale,fullKeys});assert.deepEqual(missing,[],locale+' untranslated keys');}
 const label=key=>page.evaluate(k=>window.fixture.t('tournamentDoublesPage.matchDetails.'+k),key);
 const card=page.locator('.tlg-doubles-tree-match.scored').first();
 assert.equal(await card.locator('.tlg-doubles-tree-scores').count(),2);
 const rows=await card.locator('.tlg-doubles-tree-scores').evaluateAll(nodes=>nodes.map(n=>Array.from(n.children).map(c=>c.textContent)));
 assert.deepEqual(rows,[0,1].map(side=>[0,1,2].map(i=>String(r.scores[i]?.score[side]??''))));
 await card.locator('button').focus();await page.keyboard.press('Enter');
 const dialog=page.locator('.tlg-doubles-overview-dialog');await dialog.waitFor();
 await dialog.getByRole('heading',{name:await label('playerStats')}).waitFor();
 const individualHead=dialog.locator('.tlg-doubles-stat-scroll').nth(1).locator('thead tr');
 assert.equal(await individualHead.first().locator('th').count(),3);
 assert.equal(await individualHead.last().locator('th').count(),5);
 await dialog.locator('.tlg-match-replay-open').click();
 const replay=page.locator('.tlg-doubles-replay-dialog');await replay.waitFor();
 await replay.locator('.tlg-replay-watch-button').click();
 await replay.getByRole('button',{name:await label('restart'),exact:true}).click();
 const slider=replay.getByRole('slider');assert.equal(await slider.inputValue(),'0');
 await replay.getByRole('button',{name:await label('nextPoint'),exact:true}).click();assert.equal(await slider.inputValue(),'1');
 await replay.getByRole('button',{name:await label('restart'),exact:true}).click();assert.equal(await slider.inputValue(),'0');
 await replay.getByRole('combobox').selectOption('4');
 await replay.getByRole('button',{name:await label('play'),exact:true}).click();
 await page.waitForFunction(()=>Number(document.querySelector('.tlg-doubles-replay-range').value)>0);
 await replay.getByRole('button',{name:await label('pause'),exact:true}).click();
 await slider.focus();await page.keyboard.press('End');assert.equal(await slider.inputValue(),String(r.events.length));
 assert.equal(await replay.getByRole('button',{name:await label('nextPoint'),exact:true}).isDisabled(),true);
 for(const locale of locales){await page.evaluate(l=>window.fixture.change(l),locale);await replay.getByRole('heading',{name:await label('replay'),exact:true}).waitFor();}
 await page.setViewportSize({width:390,height:844});
 const rect=await replay.boundingBox();assert(rect.x>=0&&rect.x+rect.width<=391&&rect.height<=844);
 await page.keyboard.press('Escape');await replay.waitFor({state:'hidden'});
 // The nested replay has its own Escape interaction. Close its parent using
 // the visible close control, then test Escape separately on a fresh overview.
 await dialog.locator('.tlg-match-modal-close').click();await dialog.waitFor({state:'hidden'});
 await page.evaluate(()=>window.fixture.change('en'));
 await page.locator('.tlg-doubles-tree-open').nth(1).click();await dialog.waitFor();
 await dialog.getByText(await label('noReplay'),{exact:true}).waitFor();
 assert.equal(await dialog.locator('.tlg-match-replay-open').count(),0);
 await dialog.locator('.tlg-match-modal-close').focus();
 await page.keyboard.press('Escape');await dialog.waitFor({state:'hidden'});
 const before=await page.evaluate(()=>window.fixture.calls.filter(([name])=>name==='get_completed_doubles_replay_v1').length);
 await page.locator('.tlg-doubles-tree-open').nth(2).click();await dialog.waitFor();
 assert.equal(await dialog.locator('.tlg-match-score-section').count(),0);
 assert.equal(await page.evaluate(()=>window.fixture.calls.filter(([name])=>name==='get_completed_doubles_replay_v1').length),before);
 assert.equal(await dialog.getByRole('slider').count(),0);
 assert.deepEqual(errors,[]);
 console.log(JSON.stringify({status:'PASS',localeKeys:fullKeys.length*locales.length,locales:locales.length,desktop:true,mobile:true,keyboard:true,archiveFallback:true,scheduledArchiveBlocked:true,frames:r.events.length,scope:'actual React draw and modal components; mocked archive RPC; no production network'}));
}finally{await browser?.close();if(server)await new Promise(ok=>server.close(ok));await rm(tmp,{recursive:true,force:true});}
