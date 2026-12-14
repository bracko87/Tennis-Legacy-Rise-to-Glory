import test from 'node:test'
import assert from 'node:assert/strict'
import {readFileSync} from 'node:fs'
import {notificationActionModel,safeNotificationRoute,VOTE_NOTIFICATION_ROUTE} from '../src/lib/notificationActionModel.mjs'
import {notificationCenterCopy,notificationCenterLanguages} from '../src/i18n/notificationCenterCopy.mjs'
const id='10000000-0000-4000-8000-000000000001',match='20000000-0000-4000-8000-000000000002'
const event=(notification_code,payload={},route=null)=>({notification_code,payload,route})
const primary=n=>notificationActionModel(n).actions[0]?.to
test('doubles rescheduling links to the existing match area and preparation',()=>{
 const model=notificationActionModel(event('doubles.match.rescheduled',{competition_id:id}))
 assert.equal(model.guidance,'prepare')
 assert.equal(model.actions[0].to,'/game/tournaments/'+id+'/doubles')
 assert.equal(model.actions[0].key,'prepareDoublesMatch')
 assert.ok(model.actions.some(a=>a.to.includes('prepare=1')))
})
test('direct, meaningful destinations even for generic historic routes',()=>{
 assert.equal(primary(event('community.vote.enrolled',{},'/game/overview')),VOTE_NOTIFICATION_ROUTE)
 assert.equal(primary(event('community.vote.reminder',{},'/game/overview')),VOTE_NOTIFICATION_ROUTE)
 assert.equal(primary(event('community.vote.suspended',{},'/game/overview')),'/game/contact')
 assert.equal(primary(event('national.captain.election',{},'/game/overview')),'/game/national-team?tab=elections')
 assert.equal(primary(event('national_team.callup')),'/game/national-team?tab=competition')
 assert.equal(primary(event('club.invitation.received')),'/game/tennis-club')
 assert.equal(primary(event('tournament.entry.accepted_main',{competition_id:id})), '/game/schedule?competition='+id+'&prepare=1')
 assert.equal(primary(event('tournament.match.travel_no_show',{competition_id:id,match_id:match})), '/game/tournaments/'+id+'?match='+match)
 assert.equal(primary(event('doubles.partner.invitation',{competition_id:id})), '/game/tournaments/'+id+'/doubles')
 assert.equal(primary(event('player.injury.detected')), '/game/injuries')
 assert.equal(primary(event('equipment.technical_sponsor.offer')), '/game/equipment?tab=sponsors')
 assert.equal(primary(event('premium.trial.expired')), '/game/pro-packages')
 assert.equal(primary(event('player.private_life.running_costs')), '/game/private-life')
 assert.deepEqual(notificationActionModel(event('player.private_life.running_costs',{finance:{amount:50}})).actions.map(a=>a.to),['/game/private-life','/game/finance'])
})
test('untrusted destinations and unknown notices cannot fabricate or escape routes',()=>{
 for(const bad of ['https://evil.invalid','//evil.invalid','/game/../login','/game/%2e%2e/login','/game/not-a-page','/game/tournaments/garbage','/game/players/abc','/game/overview\\evil','/game/overview\n','/game/admin/system-health'])assert.equal(safeNotificationRoute(bad),null,bad)
 assert.equal(primary(event('legacy.unknown',{action_url:'https://evil.invalid'})),undefined)
 assert.equal(primary(event('legacy.unknown',{},'/game/finance')),'/game/finance')
 assert.equal(safeNotificationRoute('/game/national-team?tab=elections'),'/game/national-team?tab=elections')
})
test('all catalog codes and voting notice types have registered destinations and translated guidance',()=>{
 const app=readFileSync('src/App.tsx','utf8')
 const paths=[...app.matchAll(/<Route path="([^"]+)"/g)].map(m=>m[1])
 const registered=path=>paths.some(p=>{const left=p.split('/'),right=path.split('/');return left.length===right.length&&left.every((s,i)=>s.startsWith(':')||s===right[i])})
 const audit=readFileSync('docs/tennis-notification-preferences-audit.md','utf8')
 const codes=[...new Set([...audit.matchAll(/\| `([a-z_]+(?:\.[a-z_]+)+)` \|/g)].map(m=>m[1]))]
 assert.ok(codes.length>=70)
 codes.push(...['enrolled','day2','day4','day7','day30','reset','reminder','premium_active','premium_queued','suspended','restored'].map(c=>'community.vote.'+c))
 assert.equal(notificationCenterLanguages.length,8)
 const fallbackLabels=new Set(['reviewInvitation','viewDoublesDraw','prepareDoublesMatch','viewDoublesResult','openDoubles','viewDraw','openPreparation','viewTournament','viewCoins','openSponsorOffers','openSponsorship','viewEquipment','openSchedule','openTraining','openHealth','viewSkills','openPrivateLife','openAccount','openFinance','openStaff','reviewCallup','voteNow','openElection','openNationalTeam','viewPlayer','open'])
 for(const code of codes){
  const model=notificationActionModel(event(code,{competition_id:id,related_player_id:match}))
  assert.ok(model.actions.length,code)
  assert.equal(model.actions.filter(a=>a.primary).length,1,code)
  assert.equal(new Set(model.actions.map(a=>a.to)).size,model.actions.length,code)
  for(const a of model.actions)assert.ok(registered(a.to.split('?')[0]),code+' '+a.to)
  for(const language of notificationCenterLanguages){
   const copy=notificationCenterCopy(language)
   assert.ok(copy.guidance[model.guidance]?.length>30,code+' '+language)
   for(const action of model.actions)assert.ok(copy.labels[action.key]||fallbackLabels.has(action.key),action.key)
  }
 }
 console.log('Checked '+codes.length+' catalog/voting codes and all eight languages')
})
test('unknown language uses English and all known copy has parity',()=>{
 const en=notificationCenterCopy('en')
 for(const lang of notificationCenterLanguages){
  const copy=notificationCenterCopy(lang)
  for(const field of ['labels','guidance']){
   assert.deepEqual(Object.keys(copy[field]),Object.keys(en[field]))
   assert.ok(Object.values(copy[field]).every(v=>typeof v==='string'&&v.trim().length>0))
  }
 }
 assert.deepEqual(notificationCenterCopy('de-DE'),notificationCenterCopy('de'))
})
