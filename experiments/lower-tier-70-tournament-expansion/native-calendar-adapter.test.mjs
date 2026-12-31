import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
import {nativeCalendarRows,nativeWeek} from './native-calendar-adapter.mjs';
const read=name=>JSON.parse(readFileSync(new URL(name,import.meta.url),'utf8'));
const manifest=read('./candidates_v2.json'),snapshot=read('./preview-data.json');
for(let w=1;w<=52;w++){
  const thursday=new Date(Date.UTC(2000,0,6+(w-1)*7));
  const month=thursday.getUTCMonth()+1;
  assert.deepEqual(nativeWeek(w),{month,monthWeek:Math.floor((thursday.getUTCDate()-1)/7)+1});
}
for(const t of manifest.tournaments) {
  assert.deepEqual(nativeWeek(t.season_week),{month:t.calendar_month,monthWeek:t.month_week},'Manifest and native calendar disagree: '+t.slug);
}
for(const season of [1,2]) for(const world of ['ATP','WTA']){
  const rows=Array.from({length:12},(_,i)=>nativeCalendarRows(manifest,snapshot,season,world,i+1)).flat();
  assert.equal(rows.length,season===1?35:70);
  assert.equal(new Set(rows.map(r=>r.schedule_slot_id)).size,rows.length);
  for(const row of rows){
    assert.equal(row.world,world);
    assert.equal(row.season_number,season);
    assert.equal(row.calendar_month,nativeWeek(row.season_week).month);
    assert.equal(row.month_week,nativeWeek(row.season_week).monthWeek);
    assert.equal(row.applications_open,false);
    assert.equal(row.user_status,'not_applied');
    assert(row.competition_id.startsWith('preview-'));
    assert(row.application_open_day<=row.application_close_day);
    assert(row.application_close_day<row.tournament_start_day);
    assert.equal(row.main_draw_capacity,32);
  }
}
assert.throws(()=>nativeCalendarRows(manifest,snapshot,3,'ATP',1),RangeError);
assert.throws(()=>nativeCalendarRows(manifest,snapshot,1,'invalid',1),RangeError);
assert.throws(()=>nativeCalendarRows(manifest,snapshot,1,'ATP',13),RangeError);
console.log('PASS: 52 competition weeks, 210 native calendar rows, unique IDs, both seasons and worlds, read-only fixture status');
