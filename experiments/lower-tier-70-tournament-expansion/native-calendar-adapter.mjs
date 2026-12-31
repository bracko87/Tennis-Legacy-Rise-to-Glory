import {seasonEvents,eventName,timeline} from './preview-model.mjs';

export function nativeCalendarRows(manifest,snapshot,season,world,month){
  if(![1,2].includes(season)||!['ATP','WTA'].includes(world)||!Number.isInteger(month)||month<1||month>12) throw new RangeError('Invalid preview selection');
  const countries=new Intl.DisplayNames(['en'],{type:'region'});
  return seasonEvents(manifest,season).filter(t=>t.calendar_month===month).map(t=>{
    const c=snapshot.tiers[t.category_code],d=timeline(t,season,world,manifest,snapshot);
    const id='preview-'+world+'-'+season+'-'+t.slug;
    return {
      competition_id:id,tournament_id:'preview-'+world+'-'+t.slug,edition_id:id,schedule_slot_id:id,
      world,season_number:season,season_week:t.season_week,calendar_month:month,
      month_week:Math.floor((t.season_week-1)%52)+1,phase:'full',
      tournament_name:eventName(t),city:t.city,country_code:t.country_code,country_name:countries.of(t.country_code),
      category_code:t.category_code,category_label:c.label,winner_points:c.points,
      main_draw_capacity:c.draw,qualifying_capacity_max:c.qualifying,default_qualifier_slots:c.qualifiers,
      surface:t.surface,environment:t.environment,tournament_status:'applications_not_open',
      tournament_status_label:'Scheduled (preview)',applications_open:false,
      application_open_day:Math.floor(d.open/86400),application_close_day:Math.floor(d.close/86400),
      tournament_start_day:Math.floor(d.start/86400),tournament_end_day:Math.floor(d.start/86400)+6,
      user_status:'not_applied',user_status_label:'Not applied',user_entry_projection:null
    };
  }).map((row,_,rows)=>({...row,month_week:row.season_week-Math.min(...rows.map(r=>r.season_week))+1}));
}
