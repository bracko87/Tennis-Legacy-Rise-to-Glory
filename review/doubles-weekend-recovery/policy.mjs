// Review-only policy prototype; no production DB writes.
// Day numbers are absolute game days. A Sunday deadline is required.
export function chooseFinal({endDay, weekend, semifinalDays, nowMinute, slots, duration, recovery, eligible, canRetain, blocked, nextCommitment}) {
  if (!weekend || semifinalDays.length !== 2 || semifinalDays.some(d => !Number.isInteger(d))) return {status:'review'};
  const earliest = Math.max(endDay-1, ...semifinalDays.map(d=>d+1));
  for (let day=earliest;day<=endDay+1;day++) {
    for (const minute of [...slots].sort((a,b)=>a-b)) {
      const start = day*1440+minute;
      if (start<=nowMinute+10 || minute+duration>1440) continue;
      if (!eligible(day,minute) || blocked(day,minute) || !canRetain(day,minute)) continue;
      if (nextCommitment(start+duration+recovery)) continue;
      return {status:'scheduled',day,minute,reason:day>endDay?'exceptional_monday':'weekend_final'};
    }
  }
  return {status:'manual_review'};
}
