export const months = ['January','February','March','April','May','June','July','August','September','October','November','December'];
export const days = [31,29,31,30,31,30,31,31,30,31,30,31];
export const seasonDays=366;
const day=86400;
export function dateLabel(absoluteSecond) {
  const d=Math.floor(absoluteSecond/day), season=Math.floor(d/366)+1;
  let month=0, offset=d%366;
  while(offset>=days[month]) offset-=days[month++];
  const time=absoluteSecond%day;
  return 'S'+season+' · '+months[month]+' '+(offset+1)+' · '+String(Math.floor(time/3600)).padStart(2,'0')+':'+String(Math.floor(time%3600/60)).padStart(2,'0');
}
export function weekRange(week) {
  const start=(2+(week-1)*7)*day;
  return [dateLabel(start).split(' · ')[1],dateLabel(start+6*day).split(' · ')[1]].join(' – ');
}
export function seasonEvents(manifest,season) {
  return manifest.tournaments.filter(t=>t.first_season<=season).sort((a,b)=>a.season_week-b.season_week||a.city.localeCompare(b.city));
}
export function eventName(t) {
  return t.city+(t.category_code==='challenger_50'?' Challenger':' Futures');
}
export function timeline(t,season,world,manifest,snapshot) {
  if(t.season_week<4||t.season_week>51) throw Error('Expansion uses protected week');
  const wave=t.category_code==='challenger_50'?5:6;
  const waves=[...new Set([...(snapshot.waves[world][t.season_week]||[]),...seasonEvents(manifest,season).filter(x=>x.season_week===t.season_week).map(x=>x.category_code==='challenger_50'?5:6)])].sort((a,b)=>a-b);
  const position=waves.indexOf(wave)+1;
  const start=((season-1)*366+2+(t.season_week-1)*7)*day;
  const close=start-14*day+(position-1)*day+12*3600;
  const initial=Math.max(0,start-21*day);
  return {open:Math.max(0,initial-Math.trunc((close-initial)/2)),close,lateOpen:start-14*day+(waves.length-1)*day+12*3600,lateClose:start-8*day+18*3600,draw:start-3*day+18*3600,start,position,waveCount:waves.length};
}
