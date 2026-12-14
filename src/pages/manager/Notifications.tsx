import { useCallback, useEffect, useMemo, useState } from 'react'
import { ArrowRight, Check, ChevronDown, ChevronRight } from 'lucide-react'
import { useTranslation, type TFunction } from 'react-i18next'
import { useNavigate } from 'react-router'

import { useAuth } from '../../auth/AuthContext'
import GameLayout from '../../components/layout/GameLayout'
import { useLocalization } from '../../i18n/LocalizationProvider'
import { localizeNotification, notificationTemplateKey } from '../../i18n/notificationLocalization'
import { supabase } from '../../lib/supabase'
import { notificationActionModel } from '../../lib/notificationActionModel.mjs'
import { notificationCenterCopy } from '../../i18n/notificationCenterCopy.mjs'
import '../../styles/notification-center.css'

type NotificationSeverity = 'info' | 'success' | 'warning' | 'error'
type NotificationFilter = 'all' | 'unread' | 'important' | 'tournament' | 'health' | 'equipment' | 'account' | 'community'

interface NotificationRow {
  id: string
  user_id: string
  player_id: string | null
  notification_code: string
  title: string
  message: string
  severity: NotificationSeverity
  route: string | null
  payload: Record<string, unknown>
  event_key: string | null
  created_at: string
  read_at: string | null
  archived_at: string | null
}

interface NotificationAction {
  label: string
  to: string
  primary?: boolean
}

interface ContextRow {
  label: string
  value: string
}

const FILTERS: NotificationFilter[] = ['all', 'unread', 'important', 'tournament', 'health', 'equipment', 'account', 'community']

const SEVERITY_ORDER: Record<NotificationSeverity, number> = {
  info: 1,
  success: 2,
  warning: 3,
  error: 4,
}

function relativeTime(value: string, t: TFunction, localeTag: string, realTimeZone: string) {
  const created = new Date(value).getTime()
  const seconds = Math.max(0, Math.floor((Date.now() - created) / 1000))

  if (seconds < 60) return t('notifications.time.justNow')
  const minutes = Math.floor(seconds / 60)
  if (minutes < 60) return t('notifications.time.minutesAgo', { count: minutes })
  const hours = Math.floor(minutes / 60)
  if (hours < 24) return t('notifications.time.hoursAgo', { count: hours })
  const days = Math.floor(hours / 24)
  if (days < 7) return t('notifications.time.daysAgo', { count: days })

  return new Intl.DateTimeFormat(localeTag, { timeZone: realTimeZone, hourCycle: 'h23',
    month: 'short',
    day: 'numeric',
    year: created < new Date().setFullYear(new Date().getFullYear() - 1) ? 'numeric' : undefined,
  }).format(new Date(value))
}

function fullDateTime(value: string, localeTag: string, realTimeZone: string) {
  return new Intl.DateTimeFormat(localeTag, { timeZone: realTimeZone, hourCycle: 'h23',
    year: 'numeric',
    month: 'short',
    day: 'numeric',
    hour: '2-digit',
    minute: '2-digit',
  }).format(new Date(value))
}

function payloadNumber(payload: Record<string, unknown>, key: string) {
  const value = payload[key]
  return typeof value === 'number' ? value : null
}

function payloadText(payload: Record<string, unknown>, key: string) {
  const value = payload[key]
  return typeof value === 'string' ? value : null
}

function payloadObject(payload: Record<string, unknown>, key: string) {
  const value = payload[key]
  return value && typeof value === 'object' && !Array.isArray(value)
    ? value as Record<string, unknown>
    : null
}

function categoryKey(notification: NotificationRow) {
  const payloadCategory = payloadText(notification.payload, 'notification_category')
  if (payloadCategory) return payloadCategory

  const code = notification.notification_code
  if (code.startsWith('tournament.') || code.startsWith('doubles.')) return 'tournament'
  if (code.startsWith('travel.')) return 'travel'
  if (code.startsWith('equipment.')) return 'equipment'
  if (code.startsWith('training.')) return 'training'
  if (code.startsWith('player.skill.')) return 'player_development'
  if (code.startsWith('player.fatigue.')) return 'player_condition'
  if (code.startsWith('player.health.') || code.startsWith('player.injury.') || code.startsWith('player.illness.')) return 'player_health'
  if (code.startsWith('player.private_life.')) return 'private_life'
  if (code.startsWith('avatar.') || code.startsWith('account.')) return 'account'
  if (code.startsWith('club.')) return 'club'
  if (code.startsWith('finance.')) return 'finance'
  if (code.startsWith('staff.')) return 'staff'
  if (code.startsWith('national.') || code.startsWith('national_team.')) return 'national_team'
  return 'account'
}

function categoryLabel(notification: NotificationRow, t: TFunction) {
  const key = categoryKey(notification)
  return t(`notifications.categories.${key}`, {
    defaultValue: key.replaceAll('_', ' ').replace(/\b\w/g, (letter) => letter.toUpperCase()),
  })
}

function notificationTypeLabel(notification: NotificationRow, t: TFunction) {
  const templateKey = notificationTemplateKey(notification.notification_code)
  const translated = t(`notifications.templates.${templateKey}.title`, {
    ...notification.payload,
    defaultValue: '',
  })
  if (translated) return translated

  return payloadText(notification.payload, 'notification_label')
    ?? notification.notification_code
      .split('.')
      .slice(1)
      .join(' ')
      .replaceAll('_', ' ')
      .replace(/\b\w/g, (letter) => letter.toUpperCase())
}

function severityLabel(severity: NotificationSeverity, t: TFunction) {
  return t(`notifications.severity.${severity}`)
}

function gameMomentLabel(value: Record<string, unknown> | null, t: TFunction) {
  if (!value) return null
  const season = typeof value.season === 'number' ? value.season : null
  const month = typeof value.month === 'number' ? value.month : null
  const day = typeof value.day === 'number' ? value.day : null
  if (season === null || month === null || day === null) return null
  const hour = typeof value.hour === 'number' ? value.hour : 0
  const minute = typeof value.minute === 'number' ? value.minute : 0
  return t('notifications.context.seasonMoment', { season, day: String(day).padStart(2, '0'), month: String(month).padStart(2, '0'), time: `${String(hour).padStart(2, '0')}:${String(minute).padStart(2, '0')}` })
}

function money(value: number, localeTag: string) {
  const formatted = new Intl.NumberFormat(localeTag, {
    style: 'currency',
    currency: 'USD',
    maximumFractionDigits: 0,
  }).format(Math.abs(Math.round(value)))
  return `${value < 0 ? '−' : ''}${formatted}`
}

function contextRows(notification: NotificationRow, t: TFunction, localeTag: string) {
  const payload = notification.payload
  const rows: ContextRow[] = []
  const add = (label: string, value: string | number | null | undefined) => {
    if (value === null || value === undefined || value === '') return
    const text = String(value)
    if (!rows.some((row) => row.label === label && row.value === text)) rows.push({ label, value: text })
  }

  const titleTournament = notification.title.includes(' · ')
    ? notification.title.split(' · ').slice(-1)[0]
    : null

  if (notification.notification_code.startsWith('tournament.')) {
    add(t('notifications.context.tournament'), payloadText(payload, 'tournament_name') ?? titleTournament)
    add(t('notifications.context.entryWave'), payloadText(payload, 'entry_wave'))
    add(t('notifications.context.draw'), payloadText(payload, 'draw_type')?.replaceAll('_', ' '))
    add(t('notifications.context.priority'), payloadNumber(payload, 'priority'))
    add(t('notifications.context.nextEntryWave'), payloadText(payload, 'next_entry_wave'))
    add(t('notifications.context.tournamentStart'), gameMomentLabel(payloadObject(payload, 'tournament_start'), t))
    add(t('notifications.context.acceptedPlayers'), payloadNumber(payload, 'accepted_players'))
    add(t('notifications.context.minimumPlayers'), payloadNumber(payload, 'minimum_players'))
    const refunded = payloadNumber(payload, 'refunded_amount')
    if (refunded !== null) add(t('notifications.context.refunded'), money(refunded, localeTag))
  }

  if (notification.notification_code.startsWith('doubles.')) {
    add(t('notifications.context.tournament'), payloadText(payload, 'tournament_name') ?? titleTournament)
    add(t('notifications.context.city'), payloadText(payload, 'city'))
    add(t('notifications.context.partner'), payloadText(payload, 'partner_name') ?? payloadText(payload, 'proposed_partner_name'))
    add(t('notifications.context.opponents'), payloadText(payload, 'opponents'))
    add(t('notifications.context.round'), payloadText(payload, 'round_label'))
    add(t('notifications.context.entryStatus'), payloadText(payload, 'entry_status')?.replaceAll('_', ' '))
    add(t('notifications.context.result'), payloadText(payload, 'result')?.replace(/\\b\\w/g, (letter) => letter.toUpperCase()))
    add(t('notifications.context.partnershipDeadline'), gameMomentLabel(payloadObject(payload, 'partnership_deadline'), t))
    add(t('notifications.context.tournamentStart'), gameMomentLabel(payloadObject(payload, 'tournament_start'), t))
    add(t('notifications.context.tournamentEnd'), gameMomentLabel(payloadObject(payload, 'tournament_end'), t))

    if(notification.notification_code==='doubles.match.rescheduled'){
      const slot=(prefix:string)=>{
        const week=payloadNumber(payload,prefix+'season_week'),day=payloadNumber(payload,prefix+'day'),minute=payloadNumber(payload,prefix+'start_minute'),court=payloadNumber(payload,prefix+'court_number')
        if(week===null||day===null||minute===null)return null
        return [t('notifications.context.seasonWeekDay',{week,day}),String(Math.floor(minute/60)).padStart(2,'0')+':'+String(minute%60).padStart(2,'0'),court!==null?t('notifications.context.courtNumber',{court}):null].filter(Boolean).join(' · ')
      }
      add(t('notifications.context.previousSchedule'),slot('previous_'))
      add(t('notifications.context.newSchedule'),slot(''))
      add(t('notifications.context.rescheduleReason'),t('notifications.rescheduleReasons.'+(payload.schedule_reason==='conflict_rescheduled'?'conflict':'unspecified')))
    }
    const seasonWeek = payloadNumber(payload, 'season_week')
    const matchDay = payloadNumber(payload, 'day')
    const startMinute = payloadNumber(payload, 'start_minute')
    if (seasonWeek !== null && matchDay !== null) add(t('notifications.context.matchDay'), t('notifications.context.seasonWeekDay', { week: seasonWeek, day: matchDay }))
    if (startMinute !== null) {
      const hour = Math.floor(startMinute / 60)
      const minute = startMinute % 60
      add(t('notifications.context.matchTime'), `${String(hour).padStart(2, '0')}:${String(minute).padStart(2, '0')}`)
    }
    const court = payloadNumber(payload, 'court_number')
    if (court !== null) add(t('notifications.context.court'), t('notifications.context.courtNumber', { court }))
    const sets = payloadNumber(payload, 'sets_played')
    const games = payloadNumber(payload, 'games_played')
    if (sets !== null) add(t('notifications.context.setsPlayed'), sets)
    if (games !== null) add(t('notifications.context.gamesPlayed'), games)

    const bracketSize = payloadNumber(payload, 'bracket_size')
    if (bracketSize !== null) add(t('notifications.context.drawSize'), t('notifications.context.teamsCount', { count: bracketSize }))
  }

  if (notification.notification_code.startsWith('national.') || notification.notification_code.startsWith('national_team.')) {
    add(t('notifications.context.association'), payloadText(payload, 'association_name'))
    add(t('notifications.context.captain'), payloadText(payload, 'captain_name'))
    add(t('notifications.context.opponent'), payloadText(payload, 'opponent_name'))
    add(t('notifications.context.hostCity'), payloadText(payload, 'host_city'))
    add(t('notifications.context.votingDeadline'), payloadText(payload, 'voting_deadline_label'))
    const round = payloadNumber(payload, 'round')
    if (round !== null) add(t('notifications.context.electionRound'), round)
    const responseDeadline = payloadNumber(payload, 'response_deadline_absolute_day')
    if (responseDeadline !== null) add(t('notifications.context.responseDeadline'), t('notifications.context.gameDay', { day: responseDeadline }))
    const compensation = payloadNumber(payload, 'expected_compensation_usd')
    if (compensation !== null) add(t('notifications.context.appearancePayment'), money(compensation, localeTag))
  }

  if (notification.notification_code.startsWith('travel.')) {
    const city = payloadText(payload, 'destination_city')
    const country = payloadText(payload, 'destination_country_code')
    add(t('notifications.context.destination'), [city, country].filter(Boolean).join(' · '))
    const km = payloadNumber(payload, 'distance_km')
    if (km !== null) add(t('notifications.context.distance'), `${new Intl.NumberFormat(localeTag).format(Math.round(km))} km`)
    const gross = payloadNumber(payload, 'gross_travel_fatigue')
    if (gross !== null) add(t('notifications.context.grossFatigue'), `+${gross}`)
    const recovery = payloadNumber(payload, 'travel_day_recovery')
    if (recovery !== null) add(t('notifications.context.travelDayRecovery'), `−${recovery}`)
    const net = payloadNumber(payload, 'fatigue_change')
    if (net !== null) add(t('notifications.context.netFatigue'), `${net >= 0 ? '+' : ''}${net}`)
    const finance = payloadObject(payload, 'finance')
    const amount = finance && typeof finance.amount === 'number' ? finance.amount : null
    if (amount !== null) add(t('notifications.context.travelCost'), money(amount, localeTag))
  }

  const before = payloadNumber(payload, 'fatigue_before')
  const after = payloadNumber(payload, 'fatigue_after')
  if (before !== null && after !== null) add(t('notifications.context.fatigue'), `${before}/100 → ${after}/100`)

  const skill = payloadText(payload, 'skill')
  const oldValue = payloadNumber(payload, 'old_value')
  const newValue = payloadNumber(payload, 'new_value')
  if (skill) add(t('notifications.context.skill'), skill)
  if (oldValue !== null && newValue !== null) add(t('notifications.context.skillChange'), `${oldValue} → ${newValue}`)

  const risk = payloadObject(payload, 'risk')
  if (risk) {
    if (typeof risk.risk_level === 'string') add(t('notifications.context.riskLevel'), risk.risk_level)
    if (typeof risk.risk_percent === 'number') add(t('notifications.context.risk'), `${risk.risk_percent.toFixed(2)}%`)
    if (Array.isArray(risk.reasons)) add(t('notifications.context.riskFactors'), risk.reasons.filter((item) => typeof item === 'string').join(' · '))
  }

  const sponsorCategory = payloadText(payload, 'category')
  if (notification.notification_code.startsWith('equipment.') && sponsorCategory) {
    add(t('notifications.context.equipmentCategory'), sponsorCategory === 'apparel' ? t('notifications.context.apparel') : sponsorCategory === 'racket' ? t('notifications.context.racket') : sponsorCategory === 'shoes' ? t('notifications.context.shoes') : sponsorCategory)
  }
  add(t('notifications.context.daysRemaining'), payloadNumber(payload, 'days_remaining'))

  if (notification.notification_code === 'account.birthday_gift') {
    const reward = payloadNumber(payload, 'reward_amount')
    if (reward !== null) add(t('notifications.context.birthdayReward'), t('common.coinsCount', { count: reward }))
    add(t('notifications.context.rewardYear'), payloadNumber(payload, 'reward_year'))
  }

  if (notification.notification_code.startsWith('avatar.')) {
    add(t('notifications.context.requestStatus'), payloadText(payload, 'status')?.replaceAll('_', ' '))
  }

  if (notification.notification_code.startsWith('player.private_life.')) {
    add(t('notifications.context.billingMonth'), payloadText(payload, 'month_name'))
    const total = payloadNumber(payload, 'total_cost')
    if (total !== null) add(t('notifications.context.totalCost'), money(-Math.abs(total), localeTag))
  }

  const progress = payloadNumber(payload, 'progress_percent')
  if (progress !== null) add(t('notifications.context.recoveryProgress'), `${progress}%`)

  const conditionCode = payloadText(payload, 'condition_code') ?? payloadText(payload, 'injury_code') ?? payloadText(payload, 'illness_code')
  if (conditionCode) add(t('notifications.context.condition'), conditionCode.replaceAll('_', ' '))

  return rows
}

function dedupeNotifications(items: NotificationRow[]) {
  const normal: NotificationRow[] = []
  const fatigue = new Map<string, NotificationRow>()

  for (const item of items) {
    if (!item.notification_code.startsWith('player.fatigue.')) {
      normal.push(item)
      continue
    }
    const fatigueAfter = payloadNumber(item.payload, 'fatigue_after')
    const key = `${item.player_id ?? 'none'}:${item.created_at}:${fatigueAfter ?? 'none'}`
    const current = fatigue.get(key)
    if (!current || SEVERITY_ORDER[item.severity] > SEVERITY_ORDER[current.severity]) fatigue.set(key, item)
  }

  return [...normal, ...fatigue.values()].sort((a, b) => new Date(b.created_at).getTime() - new Date(a.created_at).getTime())
}

function matchesFilter(notification: NotificationRow, filter: NotificationFilter) {
  if (filter === 'all') return true
  if (filter === 'unread') return !notification.read_at
  if (filter === 'important') return notification.severity === 'warning' || notification.severity === 'error'

  const category = categoryKey(notification)
  if (filter === 'tournament') return category === 'tournament' || category === 'travel'
  if (filter === 'health') return ['player_health', 'player_condition', 'player_development', 'training'].includes(category)
  if (filter === 'equipment') return category === 'equipment'
  if (filter === 'account') return ['account', 'finance', 'private_life', 'staff'].includes(category)
  if (filter === 'community') return ['national_team', 'club'].includes(category)
  return true
}

export default function NotificationsPage() {
  const { t, i18n } = useTranslation()
  const copy = notificationCenterCopy(i18n.resolvedLanguage || i18n.language)
  const { localeTag, realTimeZone } = useLocalization()
  const navigate = useNavigate()
  const { user } = useAuth()
  const [notifications, setNotifications] = useState<NotificationRow[]>([])
  const [filter, setFilter] = useState<NotificationFilter>('all')
  const [expandedId, setExpandedId] = useState<string | null>(null)
  const [loading, setLoading] = useState(true)
  const [busy, setBusy] = useState(false)
  const [error, setError] = useState<string | null>(null)

  const loadNotifications = useCallback(async () => {
    if (!user?.id) {
      setNotifications([])
      setLoading(false)
      return
    }

    const { data, error: loadError } = await supabase
      .from('user_notifications')
      .select('id, user_id, player_id, notification_code, title, message, severity, route, payload, event_key, created_at, read_at, archived_at')
      .eq('user_id', user.id)
      .is('archived_at', null)
      .order('created_at', { ascending: false })
      .limit(150)

    if (loadError) {
      setError(loadError.message)
      setNotifications([])
    } else {
      setError(null)
      setNotifications((data ?? []) as NotificationRow[])
    }

    setLoading(false)
  }, [user?.id])

  useEffect(() => {
    void loadNotifications()
    if (!user?.id) return

    const channel = supabase
      .channel(`notification-center-${user.id}`)
      .on(
        'postgres_changes',
        {
          event: '*',
          schema: 'public',
          table: 'user_notifications',
          filter: `user_id=eq.${user.id}`,
        },
        () => void loadNotifications(),
      )
      .subscribe()

    return () => {
      void supabase.removeChannel(channel)
    }
  }, [loadNotifications, user?.id])

  const normalizedNotifications = useMemo(() => dedupeNotifications(notifications), [notifications])
  const unreadCount = useMemo(() => normalizedNotifications.filter((item) => !item.read_at).length, [normalizedNotifications])
  const importantCount = useMemo(
    () => normalizedNotifications.filter((item) => item.severity === 'warning' || item.severity === 'error').length,
    [normalizedNotifications],
  )
  const visibleNotifications = useMemo(
    () => normalizedNotifications.filter((item) => matchesFilter(item, filter) || (filter === 'unread' && item.id === expandedId)),
    [filter, normalizedNotifications, expandedId],
  )

  async function markRead(notification: NotificationRow) {
    if (notification.read_at) return true

    const readAt = new Date().toISOString()
    const { error: updateError } = await supabase
      .from('user_notifications')
      .update({ read_at: readAt })
      .eq('id', notification.id)
      .eq('user_id', user?.id ?? '')

    if (updateError) {
      setError(updateError.message)
      return false
    }

    setNotifications((items) => items.map((item) => (
      item.id === notification.id ? { ...item, read_at: readAt } : item
    )))
    return true
  }

  async function toggleNotification(notification: NotificationRow) {
    if (expandedId === notification.id) {
      setExpandedId(null)
      return
    }
    setExpandedId(notification.id)
    await markRead(notification)
  }

  async function markAllRead() {
    if (!user?.id || unreadCount === 0 || busy) return

    setBusy(true)
    const readAt = new Date().toISOString()
    const { error: updateError } = await supabase
      .from('user_notifications')
      .update({ read_at: readAt })
      .eq('user_id', user.id)
      .is('read_at', null)
      .is('archived_at', null)

    if (updateError) {
      setError(updateError.message)
    } else {
      setNotifications((items) => items.map((item) => ({ ...item, read_at: item.read_at ?? readAt })))
    }
    setBusy(false)
  }

  async function dismiss(notification: NotificationRow) {
    const archivedAt = new Date().toISOString()
    const { error: updateError } = await supabase
      .from('user_notifications')
      .update({ archived_at: archivedAt })
      .eq('id', notification.id)
      .eq('user_id', user?.id ?? '')

    if (updateError) {
      setError(updateError.message)
      return
    }

    setNotifications((items) => items.filter((item) => item.id !== notification.id))
    setExpandedId((current) => current === notification.id ? null : current)
  }

  async function openAction(notification: NotificationRow, action: NotificationAction) {
    await markRead(notification)
    navigate(action.to)
  }

  return (
    <GameLayout title={t('notifications.pageTitle')} subtitle={t('notifications.pageSubtitle')}>
      <section className="tlg-v2-command tlg-notification-command">
        <div className="tlg-v2-command-inner tlg-notification-command-inner">
          <div>
            <span className="tlg-v2-command-kicker">{t('notifications.center')}</span>
            <h2>{t('notifications.careerNotifications')}</h2>
            <p>{t('notifications.intro')}</p>
          </div>
          <div className="tlg-notification-summary" aria-label={t('notifications.summaryAria')}>
            <div><span>{t('notifications.unread')}</span><strong>{unreadCount}</strong></div>
            <div><span>{t('notifications.important')}</span><strong>{importantCount}</strong></div>
            <div><span>{t('notifications.total')}</span><strong>{normalizedNotifications.length}</strong></div>
          </div>
        </div>
      </section>

      <section className="tlg-notification-panel">
        <header className="tlg-notification-toolbar">
          <div className="tlg-notification-filters" role="tablist" aria-label={t('notifications.filtersAria')}>
            {FILTERS.map((item) => (
              <button
                type="button"
                key={item}
                className={filter === item ? 'active' : ''}
                role="tab" aria-selected={filter === item}
                onClick={() => { setExpandedId(null); setFilter(item) }}
              >
                {item === 'community' ? copy.labels.communityFilter : t(`notifications.filters.${item}`)}
                {item === 'unread' && unreadCount > 0 ? ` (${unreadCount})` : ''}
                {item === 'important' && importantCount > 0 ? ` (${importantCount})` : ''}
              </button>
            ))}
          </div>
          <div className="tlg-notification-management-actions">
            <button type="button" className="tlg-notification-mark-all" disabled={unreadCount === 0 || busy} onClick={markAllRead}>
              {busy ? t('notifications.updating') : t('notifications.markAllRead')}
            </button>
            <button type="button" className="tlg-notification-manage-preferences" onClick={() => navigate('/game/preferences')}>
              {t('preferencesCenter.inGame')}
            </button>
          </div>
        </header>

        {error && <div className="tlg-notification-error">{t('notifications.updateError', { error })}</div>}

        {loading ? (
          <div className="tlg-notification-empty">{t('notifications.loading')}</div>
        ) : visibleNotifications.length === 0 ? (
          <div className="tlg-notification-empty">
            <strong>{filter === 'unread' ? t('notifications.noUnread') : t('notifications.noCategory')}</strong>
            <p>{filter === 'unread' ? t('notifications.allRead') : t('notifications.emptyCategory')}</p>
          </div>
        ) : (
          <div className="tlg-notification-list">
            {visibleNotifications.map((notification) => {
              const expanded = expandedId === notification.id
              const display = localizeNotification(notification, t)
              const rows = contextRows(notification, t, localeTag)
              const model = notificationActionModel(notification)
              const actions: NotificationAction[] = model.actions.map((action) => ({
                to: action.to, primary: action.primary,
                label: copy.labels[action.key] || t(`notifications.actions.${action.key}`),
              }))
              const originalMessage = notification.message?.trim()
              const richerSource = originalMessage && originalMessage !== display.message.trim() && originalMessage.length > display.message.trim().length + 12
              const guidance = copy.guidance[model.guidance] || copy.guidance.review
              const detailId = `notification-detail-${notification.id}`

              return (
                <article
                  key={notification.id}
                  className={`tlg-notification-item severity-${notification.severity} ${notification.read_at ? 'read' : 'unread'} ${expanded ? 'expanded' : ''}`}
                >
                  <div className="tlg-notification-status" aria-hidden="true" />
                  <div className="tlg-notification-copy">
                    <div className="tlg-notification-meta">
                      <span>{categoryLabel(notification, t)}</span>
                      <time dateTime={notification.created_at}>{relativeTime(notification.created_at, t, localeTag, realTimeZone)}</time>
                      {!notification.read_at && <b>{t('notifications.unread')}</b>}
                    </div>
                    <h3><button type="button" className="tlg-notification-title-button" aria-expanded={expanded} aria-controls={expanded ? detailId : undefined} onClick={() => void toggleNotification(notification)}>{display.title}</button></h3>
                    {!expanded && <p className="tlg-notification-summary-message">{display.message}</p>}
                    <div className="tlg-notification-card-badges">
                      <span className={`severity-chip severity-${notification.severity}`}>{severityLabel(notification.severity, t)}</span>
                    </div>
                  </div>
                  <div className="tlg-notification-row-actions">
                    <button type="button" className="tlg-notification-expand" aria-label={expanded ? t('notifications.collapse') : t('notifications.openDetails')} aria-expanded={expanded} aria-controls={expanded ? detailId : undefined} onClick={() => void toggleNotification(notification)}>
                      <span>{expanded ? t('common.hide') : t('common.details')}</span>
                      {expanded ? <ChevronDown size={15}/> : <ChevronRight size={15}/>}
                    </button>
                  </div>

                  {expanded && (
                    <div id={detailId} className="tlg-notification-detail">
                      <div className="tlg-notification-detail-columns">
                        <section className="tlg-notification-narrative">
                          <div className="tlg-notification-detail-copy">
                            <h4>{copy.labels.whatHappened}</h4>
                            <p>{display.message}</p>
                            {richerSource && <div className="tlg-notification-original"><span>{copy.labels.sourceMessage}</span><p>{originalMessage}</p></div>}
                          </div>
                          <div className="tlg-notification-next">
                            <h4>{copy.labels.nextSteps}</h4>
                            <p>{guidance}</p>
                            <div className="tlg-notification-detail-actions">
                              {actions.length > 0 ? actions.map((action) => (
                                <button type="button" key={action.to} className={action.primary ? 'primary' : ''} onClick={() => void openAction(notification, action)}>
                                  {action.label}{action.primary && <ArrowRight size={15}/>}
                                </button>
                              )) : <span className="tlg-notification-no-action">{t('notifications.noActiveDestination')}</span>}
                            </div>
                          </div>
                        </section>
                        <section className="tlg-notification-facts">
                          <h4>{copy.labels.eventDetails}</h4>
                          <dl className="tlg-notification-detail-grid">
                            {rows.map((row) => <div key={`${row.label}:${row.value}`}><dt>{row.label}</dt><dd>{row.value}</dd></div>)}
                            <div><dt>{t('notifications.created')}</dt><dd>{fullDateTime(notification.created_at, localeTag, realTimeZone)}</dd></div>
                            <div><dt>{t('notifications.category')}</dt><dd>{categoryLabel(notification, t)}</dd></div>
                            <div><dt>{t('notifications.type')}</dt><dd>{notificationTypeLabel(notification, t)}</dd></div>
                            <div><dt>{t('notifications.priority')}</dt><dd>{severityLabel(notification.severity, t)}</dd></div>
                            <div><dt>{t('notifications.status')}</dt><dd>{notification.read_at ? t('notifications.read') : t('notifications.unread')}</dd></div>
                          </dl>
                        </section>
                      </div>
                      <footer className="tlg-notification-detail-footer">
                        {!notification.read_at && <button type="button" onClick={() => void markRead(notification)}><Check size={15}/>{copy.labels.markRead}</button>}
                        <button type="button" onClick={() => void dismiss(notification)}>{t('notifications.dismiss')}</button>
                      </footer>
                    </div>
                  )}
                </article>
              )
            })}
          </div>
        )}
      </section>
    </GameLayout>
  )
}
