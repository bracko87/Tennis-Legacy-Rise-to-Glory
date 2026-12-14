import test from 'node:test'
import assert from 'node:assert/strict'
import { readFileSync } from 'node:fs'
import { VOTE_SITES,DAILY_PROVIDERS,providerVoteUrl } from '../src/lib/tennisVoteSites.mjs'
import { tennisVoteCopy } from '../src/i18n/tennisVoteCopy.mjs'
import { DAY,WAIT,EXPIRY,RATING_INTERVAL,initialSimulation,loadSimulation,storageKey,reconcile,startVote,confirmVote,isDone,startedAt } from '../src/lib/tennisVoteSimulation.mjs'
const t=Date.parse('2026-12-01T10:00:00Z')
const fresh=()=>({...initialSimulation(),accepted:true})
const complete=(s,now)=>DAILY_PROVIDERS.reduce((a,p)=>confirmVote(startVote(a,p,now),p,now+WAIT),s)
test('tennis-only registry, six daily, one optional, one disabled',()=>{
 assert.equal(DAILY_PROVIDERS.length,6)
 assert.equal(VOTE_SITES.filter(x=>x.role==='optional').length,1)
 assert.equal(VOTE_SITES.filter(x=>x.role==='disabled').length,1)
 assert.ok(VOTE_SITES.every(x=>!x.url.includes('propeloton')))
 assert.match(VOTE_SITES.find(x=>x.id==='arena_top100').url,/u=bracko87$/)
 assert.match(VOTE_SITES.find(x=>x.id==='browsergameradar').url,/tennis-legacy-rise-to-glory$/)
})
test('consent, timer, expiry and duplicates',()=>{
 const p=DAILY_PROVIDERS[0]
 assert.equal(startedAt(startVote(initialSimulation(),p,t),p),null)
 const s=startVote(fresh(),p,t)
 assert.equal(confirmVote(s,p,t+WAIT-1).events.length,0)
 assert.equal(confirmVote(s,p,t+EXPIRY).events.length,0)
 const done=confirmVote(s,p,t+WAIT)
 assert.equal(done.events.length,1)
 assert.equal(confirmVote(done,p,t+WAIT).events.length,1)
 assert.equal(startVote(done,p,t+WAIT).events.length,1)
 assert.equal(done.wallet,100)
 assert.equal(done.streak,0)
})
test('7-day rewards, 30-day settlement and repeated cycles',()=>{
 let s=fresh()
 for(let day=1;day<=60;day++){
  s=complete(s,t+(day-1)*DAY)
  if(day===2){assert.equal(s.pendingCoins,3);assert.equal(s.wallet,100)}
  if(day===4){assert.equal(s.pendingCoins,6);assert.equal(s.wallet,100)}
  if(day===7){assert.equal(s.wallet,110);assert.equal(s.pendingCoins,0)}
  if(day===28)assert.equal(s.wallet,140)
  if(day===30){assert.equal(s.wallet,145);assert.equal(s.limitedPremiumDays,10);assert.equal(s.cycle,0);assert.equal(s.streak,0)}
 }
 assert.equal(s.wallet,190)
 assert.equal(s.limitedPremiumDays,20)
})
test('missed day cancels only pending rewards; midnight rejects stale intents',()=>{
 let s=fresh()
 for(let i=0;i<11;i++)s=complete(s,t+i*DAY)
 assert.equal(s.wallet,110);assert.equal(s.pendingCoins,6)
 s=reconcile(s,t+12*DAY)
 assert.equal(s.wallet,110);assert.equal(s.pendingCoins,0);assert.equal(s.streak,0)
 const p=DAILY_PROVIDERS[0], late=Date.parse('2026-12-01T23:59:50Z')
 assert.equal(confirmVote(startVote(fresh(),p,late),p,late+WAIT).events.length,0)
})
test('optional confirmation and reload isolation',()=>{
 let s=confirmVote(startVote(fresh(),'onlinesportmanagers',t),'onlinesportmanagers',t+WAIT)
 assert.equal(isDone(s,'onlinesportmanagers',t+WAIT),true)
 assert.equal(isDone(s,'onlinesportmanagers',t+WAIT+RATING_INTERVAL),false)
 assert.equal(s.events.length,0);assert.equal(s.wallet,100);assert.equal(s.streak,0)
 const p=DAILY_PROVIDERS[0];s=startVote(s,p,t+WAIT)
 const store=new Map([[storageKey('A'),JSON.stringify(s)]])
 const storage={getItem:k=>store.get(k)??null}
 const a=loadSimulation(storage,'A',t+WAIT+1)
 assert.equal(startedAt(a,p),t+WAIT);assert.equal(isDone(a,'onlinesportmanagers',t+WAIT+1),true)
 assert.equal(loadSimulation(storage,'B',t+WAIT).accepted,false)
})
test('all eight languages contain complete preview copy',()=>{
 assert.deepEqual(Object.keys(tennisVoteCopy).sort(),['de','en','es','fr','it','pt','ru','sr'])
 for(const copy of Object.values(tennisVoteCopy)){
  assert.deepEqual(Object.keys(copy).sort(),Object.keys(tennisVoteCopy.en).sort())
  assert.ok(Object.values(copy).every(v=>typeof v==='string'&&v.trim().length))
 }
})
test('production disabled; preview never invokes backend commerce',()=>{
 const ui=readFileSync(new URL('../src/components/layout/TennisVotePreview.tsx',import.meta.url),'utf8')
 const build=readFileSync(new URL('../scripts/build.mjs',import.meta.url),'utf8')
 const header=readFileSync(new URL('../src/components/layout/GameHeader.tsx',import.meta.url),'utf8')
 assert.match(build,/__TL_VOTE_PREVIEW__: JSON.stringify\(!isProd\)/)
 assert.match(ui,/\['localhost','127.0.0.1','\[::1\]'\]/)
 assert.match(header,/isTennisVotePreview\(\).*key=\{user.id\}/)
 assert.doesNotMatch(ui.slice(ui.indexOf('function LocalVote('),ui.indexOf('function LiveVote(')),/supabase|\.rpc\(|functions.invoke|useCommerce/)
 assert.match(build,/__TL_VOTE_REWARDS__: JSON.stringify\(voteLocal\)/)
 assert.match(ui,/useState\(false\)/)
 assert.doesNotMatch(ui,/openLinks|localConfirm/)
 assert.match(ui,/href=\{site.url\} target="_blank" rel="noopener noreferrer" onClick=\{e=>start\(site,e\)\}/)
 assert.match(ui,/event.preventDefault\(\);return/)
 assert.match(ui,/setSim\(s=>startVote\(s,site.id,t\)\)/)
 assert.match(ui,/\{c.confirm\}/)
})

test('documented Arena link uses opaque intent, never an account ID or provider-supplied URL',()=>{
 const token='00000000-0000-4000-8000-000000000001';
 const url=new URL(providerVoteUrl('arena_top100',token));
 assert.equal(url.origin,'https://www.arena-top100.com');
 assert.equal(url.searchParams.get('u'),'bracko87');assert.equal(url.searchParams.get('id'),token);
 assert.equal(providerVoteUrl('https://untrusted.invalid',token),null);
 assert.equal(providerVoteUrl('arena_top100','invalid'),null);
 assert.equal(providerVoteUrl('webgamecharts',token),null);
});

test('Browser Game Radar carries only the opaque intent in the public vote link',()=>{
 const token='00000000-0000-4000-8000-000000000001';
 const url=new URL(providerVoteUrl('browsergameradar',token));
 assert.equal(url.origin,'https://www.browsergameradar.com');
 assert.equal(url.pathname,'/vote/tennis-legacy-rise-to-glory');
 assert.equal(url.searchParams.get('tennis_intent'),token);
 assert.equal([...url.searchParams.keys()].length,1);
});
