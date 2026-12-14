import type { TFunction } from 'i18next'

export interface LocalizableNotification {
  notification_code: string
  title: string
  message: string
  payload?: Record<string, unknown> | null
}

export function notificationTemplateKey(code: string) {
  return code.replaceAll('.', '_')
}

export function localizeNotification<T extends LocalizableNotification>(notification: T, t: TFunction) {
  const key = notificationTemplateKey(notification.notification_code)
  const values = { ...(notification.payload ?? {}) }
  if(notification.notification_code==='doubles.match.rescheduled'){
    const slot=(prefix:string)=>{
      const week=values[prefix+'season_week'],day=values[prefix+'day'],minute=values[prefix+'start_minute'],court=values[prefix+'court_number']
      if(typeof week!=='number'||typeof day!=='number'||typeof minute!=='number')return values[prefix?'previous_schedule':'new_schedule']
      const time=String(Math.floor(minute/60)).padStart(2,'0')+':'+String(minute%60).padStart(2,'0')
      return [t('notifications.context.seasonWeekDay',{week,day}),time,typeof court==='number'?t('notifications.context.courtNumber',{court}):null].filter(Boolean).join(' · ')
    }
    values.previous_schedule=slot('previous_')
    values.new_schedule=slot('')
    values.reason_text=t('notifications.rescheduleReasons.'+(values.schedule_reason==='conflict_rescheduled'?'conflict':'unspecified'))
  }

  return {
    title: t(`notifications.templates.${key}.title`, {
      ...values,
      defaultValue: notification.title,
    }),
    message: t(`notifications.templates.${key}.message`, {
      ...values,
      defaultValue: notification.message,
    }),
  }
}
