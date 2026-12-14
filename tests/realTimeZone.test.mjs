import test from 'node:test'
import assert from 'node:assert/strict'
import { formatRealTimestamp, isValidTimeZone, resolveRealTimeZone, realTimeZoneOptions } from '../src/lib/realTimeZone.ts'
const time = (instant, zone) => formatRealTimestamp(instant, 'en-GB', zone, {hour:'2-digit',minute:'2-digit'})
test('Berlin winter and summer use correct offsets without labels',()=>{
 assert.equal(time('2026-12-02T12:30:00Z','Europe/Berlin'),'13:30')
 assert.equal(time('2027-07-02T12:30:00Z','Europe/Berlin'),'14:30')
 assert.equal(time('2026-12-02T12:30:00Z','America/New_York'),'07:30')
 assert.equal(time('2026-12-02T12:30:00Z','Asia/Tokyo'),'21:30')
})
test('date rollover uses the selected zone, never alters instant',()=>{
 const instant = new Date('2026-12-02T23:30:00Z')
 const before=instant.getTime()
 assert.equal(formatRealTimestamp(instant,'en-GB','Europe/Berlin',{day:'2-digit',month:'2-digit',year:'numeric'}),'03/12/2026')
 assert.equal(instant.getTime(),before)
})
test('automatic and invalid preferences are safe; Berlin is selectable',()=>{
 assert.equal(isValidTimeZone('Not/AZone'),false)
 assert.equal(isValidTimeZone('+01:00'),false)
 assert.equal(isValidTimeZone('auto'),true)
 assert.ok(isValidTimeZone(resolveRealTimeZone('auto')))
 assert.ok(realTimeZoneOptions('Europe/Berlin').includes('Europe/Berlin'))
 assert.equal(formatRealTimestamp('invalid','en-GB','Europe/Berlin'),'—')
})
test('even explicit zone names are omitted',()=>{
 assert.equal(formatRealTimestamp('2026-12-02T12:30:00Z','en-GB','Europe/Berlin',{hour:'2-digit',minute:'2-digit',timeZoneName:'short'}),'13:30')
})


test('time zone selector shares the exact travel preference label and select styling', async()=>{
 const {readFileSync}=await import('node:fs')
 const preferences=readFileSync(new URL('../src/pages/manager/GamePreferences.tsx',import.meta.url),'utf8')
 const travel=readFileSync(new URL('../src/components/private-life/TravelPreferenceSettings.tsx',import.meta.url),'utf8')
 assert.match(preferences,/<label className="tlg-career-preference" htmlFor="tlg-real-time-zone">\s*<span>[^\n]*<\/span>\s*<select id="tlg-real-time-zone"/)
 assert.match(travel,/<label className="tlg-career-preference">\s*<span>[^\n]*<\/span>\s*<select/)
 assert.doesNotMatch(preferences,/tlg-real-time-zone-select/)
})


test('next match surface stretches and labels the existing real-world countdown', async()=>{
 const {readFileSync}=await import('node:fs')
 const overview=readFileSync(new URL('../src/pages/dashboard/Overview.tsx',import.meta.url),'utf8')
 const css=readFileSync(new URL('../src/styles/overview-dashboard.css',import.meta.url),'utf8')
 assert.match(overview,/t\('overviewPage.nextLiveMatch'\)/)
 assert.match(overview,/className="tlg-overview-live-countdown-value"\>\{headline\}/)
 assert.match(overview,/\{realTime && <small>\{realTime\}<\/small>\}/)
 assert.match(overview,/\?match=\$\{encodeURIComponent\(match.match_id\)\}/)
 assert.match(css,/\.tlg-overview-upcoming-match-main\s*\{[^}]*display:flex;[^}]*flex:1 1 auto;/)
 assert.match(css,/\.tlg-overview-next-opponent-card \.tlg-overview-upcoming-match-box\s*\{[^}]*display:flex;[^}]*flex:1 1 auto;/)
 assert.match(css,/\.tlg-overview-live-countdown\s*\{[^}]*align-items:flex-end;/)
})


test('latest result separates and labels sets while retaining player-first scoring and empty-result fallback', async()=>{
 const {readFileSync}=await import('node:fs')
 const overview=readFileSync(new URL('../src/pages/dashboard/Overview.tsx',import.meta.url),'utf8')
 const css=readFileSync(new URL('../src/styles/overview-dashboard.css',import.meta.url),'utf8')
 assert.match(overview,/className="tlg-overview-set-scores"/)
 assert.match(overview,/sort\(\(a, b\) => a.set_number - b.set_number\)/)
 assert.match(overview,/overviewPage.resultSetLabel/)
 assert.match(overview,/result.player_side === 1 \? `\$\{set.player1_games\}-\$\{set.player2_games\}` : `\$\{set.player2_games\}-\$\{set.player1_games\}`/)
 assert.match(overview,/overviewPage.resultRecorded/)
 assert.match(css,/\.tlg-overview-set-scores\s*\{[^}]*flex-wrap:wrap;[^}]*gap:/)
})


test('latest result opens the exact completed match without nesting the opponent link', async()=>{
 const {readFileSync}=await import('node:fs')
 const overview=readFileSync(new URL('../src/pages/dashboard/Overview.tsx',import.meta.url),'utf8')
 const css=readFileSync(new URL('../src/styles/overview-dashboard.css',import.meta.url),'utf8')
 const card=overview.slice(overview.indexOf('function LatestResultCard('),overview.indexOf('function FinanceCard('))
 assert.match(card,/const tournamentPath = result \? \x60\/game\/tournaments\/\$\{result.competition_id\}\$\{doubles \? '\/doubles' : ''\}\x60/)
 assert.match(card,/className="tlg-overview-latest-match-link" to=\{\x60\$\{tournamentPath\}\?match=\$\{encodeURIComponent\(result.match_id\)\}\x60\}/)
 const matchLinkEnd = card.indexOf('</Link>',card.indexOf('className="tlg-overview-latest-match-link"'))
 assert.ok(matchLinkEnd > 0)
 assert.doesNotMatch(card.slice(card.indexOf('className="tlg-overview-latest-match-link"'),matchLinkEnd),/\/game\/players\//)
 assert.match(card.slice(matchLinkEnd),/\/game\/players\/\$\{result.opponent_id\}/)
 assert.match(card.slice(matchLinkEnd),/\/game\/players\/\$\{opponent.id\}/)
 assert.match(css,/\.tlg-overview-latest-match-box\s*\{[^}]*position:relative;/)
 assert.match(css,/\.tlg-overview-latest-match-link::after\s*\{[^}]*position:absolute;[^}]*inset:0;/)
 assert.match(css,/\.tlg-overview-latest-match-box \.opponent a\s*\{[^}]*z-index:2;/)
})
