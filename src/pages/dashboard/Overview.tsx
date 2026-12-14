import {
  Activity,
  CalendarDays,
  ChevronDown,
  ChevronRight,
  ChevronUp,
  CircleDollarSign,
  Dumbbell,
  LockKeyhole,
  Medal,
  ShoppingBag,
  Trophy,
  Users,
} from 'lucide-react'
import { useEffect, useState, type ReactNode } from 'react'
import { useTranslation } from 'react-i18next'
import { Link } from 'react-router'

import { useAuth } from '../../auth/AuthContext'
import CountryFlag from '../../components/common/CountryFlag'
import NextTournamentExtras, { NextDoublesTournamentExtras } from '../../components/dashboard/NextTournamentExtras'
import RealWorldTennisNews from '../../components/dashboard/RealWorldTennisNews'
import GameLayout from '../../components/layout/GameLayout'
import CareerLocationPreview from '../../components/private-life/CareerLocationPreview'
import SeasonTransitionNotice from '../../components/season/SeasonTransitionNotice'
import Season2Week1PreRegistration from '../../components/season/Season2Week1PreRegistration'
import usePlayerAvatarUrl from '../../hooks/usePlayerAvatarUrl'
import { useGameClock } from '../../hooks/useGameClock'
import { useLocalization } from '../../i18n/LocalizationProvider'
import PrivateLifeOverviewCard from '../../components/dashboard/PrivateLifeOverviewCard'
import { supabase } from '../../lib/supabase'
import { competitionWeekStartDayOfSeason, monthDayFromDayOfSeason } from '../../lib/competitionCalendar'
import '../../styles/overview-dashboard.css'

const CATEGORY_LABELS: Record<string, string> = {
  futures_15: 'Futures 15',
  futures_25: 'Futures 25',
  challenger_50: 'Challenger 50',
  challenger_75: 'Challenger 75',
  challenger_100: 'Challenger 100',
  challenger_125: 'Challenger 125',
  tour_250: 'Tour 250',
  tour_500: 'Tour 500',
  masters_1000: 'Masters 1000',
  grand_slam_2000: 'Grand Slam',
}

type GameDay = {
  season: number
  month: number
  day: number
  absolute_day: number
  season_week: number
}

type RankingProtectionEntry = {
  contribution_id: string
  tournament_name: string
  source_result_label: string
  ranking_points: number
  expiration_season: number
  expiration_week: number
  expiration_month: number
  expiration_day: number
  days_remaining: number
  next_edition_scheduled: boolean
}

type RankingProtectionResponse = {
  premium: boolean
  locked: boolean
  contributions: RankingProtectionEntry[]
}

type SeasonStats = {
  matches: number
  wins: number
  losses: number
  win_pct: number
  titles: number
  aces: number
  winners: number
  unforced_errors: number
  total_points_won: number
}

type NextTournament = {
  competition_id: string
  tournament_name: string
  city: string
  country_code: string
  category_code: string
  surface: string
  season_week: number
  entry_status: string
  draw_type: string
  discipline?: 'singles' | 'doubles' | 'both'
} | null

type NextMatch = {
  discipline?: 'singles' | 'doubles'
  scheduled_start_minute?: number | null
  court_number?: number | null
  partner_name?: string | null
  opponent_team_name?: string | null
  opponent_players?: { id: string; name: string; country_code: string | null }[] | null
  match_id: string
  competition_id: string
  tournament_name: string
  city: string
  country_code: string
  round_label: string
  season_week: number
  day: number
  status: string
  opponent_id: string
  opponent_first_name: string
  opponent_last_name: string
  opponent_country_code: string
} | null

type MatchSet = {
  set_number: number
  player1_games: number
  player2_games: number
  player1_tiebreak_points: number | null
  player2_tiebreak_points: number | null
  match_tiebreak?: boolean
}

type LatestResult = {
  discipline: 'singles' | 'doubles'
  match_score?: string | null
  partner_name?: string | null
  opponent_players?: { id: string; name: string; country_code: string | null }[]
  match_id: string
  competition_id: string
  tournament_name: string
  city: string
  country_code: string
  round_label: string
  won: boolean
  player_side: 1 | 2
  opponent_id?: string
  opponent_first_name?: string
  opponent_last_name?: string
  opponent_country_code?: string
  sets: MatchSet[]
} | null

type TodayTournament = {
  competition_id: string
  tournament_name: string
  city: string
  country_code: string
  category_code: string
  surface: string
  phase: string
  slot_order: number
}

type GameNewsItem = {
  match_id: string
  competition_id?: string | null
  sets?: { set_number: number; winner_games: number; loser_games: number }[]
  tournament_name: string
  round_label: string
  winner_id: string
  winner_first_name: string
  winner_last_name: string
  winner_country_code: string
  loser_id: string
  loser_first_name: string
  loser_last_name: string
  loser_country_code: string
}

type CareerNewsItem = {
  id: string
  notification_code: string
  title: string
  message: string
  severity: string
  route: string | null
  payload: Record<string, unknown>
  created_at: string
  read_at: string | null
}

type FinanceTransaction = {
  id: string
  amount: number
  description: string
  category: string
  subcategory: string
  game_absolute_day: number
}

type FinanceCommitment = {
  kind: string
  amount: number
  description: string
  due_absolute_day: number
}

type FinanceSummary = {
  balance: number
  season_income: number
  season_expenses: number
  season_net: number
  recent_transactions: FinanceTransaction[]
  upcoming_commitments: FinanceCommitment[]
}

type TrainingSummary = {
  activity_type: string
  eligible: boolean
  block_reason: string | null
  plan: {
    training_type?: string
    focus_attribute?: string | null
    intensity?: string
  }
  skills: {
    fatigue?: number
    sharpness?: number
    morale?: number
    confidence?: number
    focus?: number
    fitness?: number
  }
}

type EquipmentSlot = {
  condition: number
  item: {
    brand: string
    model: string
  }
} | null

type EquipmentAccessoryKind = 'bag' | 'bottle' | 'cap' | 'towel' | 'wristband'
const EQUIPMENT_ACCESSORY_ORDER: EquipmentAccessoryKind[] = ['bag', 'bottle', 'cap', 'towel', 'wristband']
type EquipmentSummary = {
  loadout: {
    racket?: EquipmentSlot
    shoes?: EquipmentSlot
    apparel?: EquipmentSlot
    accessories?: (NonNullable<EquipmentSlot> & { accessory_kind: EquipmentAccessoryKind })[]
  }
}
function equipmentCondition(slot: EquipmentSlot | undefined) {
  return slot && slot.condition != null && Number.isFinite(Number(slot.condition)) ? Math.max(0, Math.min(100, Number(slot.condition))) : null
}
function equipmentConditionText(value: number) {
  return `${Number(value.toFixed(2))}%`
}

type ClubSummary = {
  club: {
    id: string
    name: string
    world_rank: number
    points: number
    member_count: number
    atp_members: number
    wta_members: number
    role: string
  } | null
  coins_balance: number
}

type OverviewDashboard = {
  game_day: GameDay
  player: {
    id: string
    world: 'ATP' | 'WTA'
    current_rank: number
    ranking_points: number
  }
  season_stats: SeasonStats
  next_match: NextMatch
  next_tournament: NextTournament
  latest_result: LatestResult
  today_tournaments: TodayTournament[]
  game_news: GameNewsItem[]
  career_news: CareerNewsItem[]
  finance: FinanceSummary
  training: TrainingSummary
  equipment: EquipmentSummary
  club: ClubSummary
  staff: {
    active_count: number
    weekly_payroll: number
  }
}

function getCountryName(code: string | undefined, localeTag: string, fallback: string) {
  if (!code) return fallback
  try {
    return new Intl.DisplayNames([localeTag], { type: 'region' }).of(code) ?? code
  } catch {
    return code
  }
}

function categoryLabel(code?: string | null) {
  if (!code) return 'Tournament'
  return CATEGORY_LABELS[code] ?? code.replace(/_/g, ' ').replace(/\b\w/g, (letter) => letter.toUpperCase())
}

function titleCase(value?: string | null) {
  if (!value) return '—'
  return value.replace(/_/g, ' ').replace(/\b\w/g, (letter) => letter.toUpperCase())
}

function gameDate(day: GameDay | undefined, localeTag: string, fallback: string, seasonLabel: string) {
  if (!day) return fallback
  const dateLabel = new Intl.DateTimeFormat(localeTag, { month: 'long', day: 'numeric' })
    .format(new Date(2020, Math.max(0, day.month - 1), Math.max(1, day.day)))
  return `${dateLabel} · ${seasonLabel}`
}

function setOrdinal(number: number) {
  const remainder = number % 100
  const suffix = remainder >= 11 && remainder <= 13 ? 'th' : ({ 1: 'st', 2: 'nd', 3: 'rd' } as Record<number, string>)[number % 10] ?? 'th'
  return `${number}${suffix}`
}

export default function OverviewPage() {
  const { t } = useTranslation()
  const { localeTag, formatNumber, formatCurrency } = useLocalization()
  const { player } = useAuth()
  const [dashboard, setDashboard] = useState<OverviewDashboard | null>(null)
  const [rankingProtection, setRankingProtection] = useState<RankingProtectionResponse | null>(null)
  const [rankingProtectionOpen, setRankingProtectionOpen] = useState(false)
  const [loading, setLoading] = useState(true)
  const [error, setError] = useState<string | null>(null)

  const displayName = player ? `${player.first_name} ${player.last_name}`.trim() : t('header.playerFallback')
  const initials = player ? `${player.first_name.charAt(0)}${player.last_name.charAt(0)}`.toUpperCase() : 'TL'
  const countryName = getCountryName(player?.country_code, localeTag, t('header.countryNotSet'))
  const avatarUrl = usePlayerAvatarUrl(player?.image_path)

  useEffect(() => {
    let mounted = true
    async function load() {
      setLoading(true)
      setError(null)
      const [overviewResponse, rankingProtectionResponse] = await Promise.all([
        supabase.rpc('get_overview_dashboard_v3'),
        supabase.rpc('get_premium_ranking_protection_v1'),
      ])
      if (!mounted) return
      if (overviewResponse.error || !overviewResponse.data) {
        setError(overviewResponse.error?.message ?? t('overviewPage.loadError'))
      } else {
        setDashboard(overviewResponse.data as OverviewDashboard)
      }
      if (!rankingProtectionResponse.error && rankingProtectionResponse.data) {
        setRankingProtection(rankingProtectionResponse.data as RankingProtectionResponse)
      } else {
        setRankingProtection(null)
      }
      setLoading(false)
    }
    void load()
    let refreshing = false
    const refreshOverview = async () => {
      if (!mounted || refreshing || document.visibilityState === 'hidden') return
      refreshing = true
      try {
        const response = await supabase.rpc('get_overview_dashboard_v3')
        if (mounted && !response.error && response.data) setDashboard(response.data as OverviewDashboard)
      } finally {
        refreshing = false
      }
    }
    const timer = window.setInterval(() => void refreshOverview(), 60000)
    const onVisible = () => { if (document.visibilityState === 'visible') void refreshOverview() }
    document.addEventListener('visibilitychange', onVisible)
    return () => { mounted = false; window.clearInterval(timer); document.removeEventListener('visibilitychange', onVisible) }
  }, [])

  const latestFinance = dashboard?.finance?.recent_transactions?.slice(0, 3) ?? []
  const todayTournaments = dashboard?.today_tournaments?.slice(0, 6) ?? []
  const gameNews = dashboard?.game_news?.slice(0, 5) ?? []
  const money = (value: number | null | undefined) => formatCurrency(Math.round(Number(value) || 0), 'USD')

  return (
    <GameLayout title={t('overviewPage.title')} subtitle={t('overviewPage.subtitle')}>
      <section className="tlg-v2-command">
        <div className="tlg-v2-command-inner">
          <div>
            <span className="tlg-v2-command-kicker">{t('overviewPage.kicker')}</span>
            <h2>{t('overviewPage.welcome', { name: player?.first_name || t('overviewPage.managerFallback') })}</h2>
            <p>{dashboard
              ? t('overviewPage.loadedSummary', {
                date: gameDate(dashboard.game_day, localeTag, t('overviewPage.gameDateUnavailable'), t('overviewPage.season', { season: dashboard.game_day.season })),
                week: dashboard.game_day.season_week,
              })
              : t('overviewPage.loadingSummary')}</p>
          </div>

          <div className="tlg-v2-player-card">
            <div className="tlg-v2-player-row">
              <div className="tlg-v2-player-avatar">
                {avatarUrl ? <img src={avatarUrl} alt={displayName} /> : initials}
              </div>
              <div className="tlg-v2-player-copy">
                <span>{t('overviewPage.professionalProfile')}</span>
                <strong>{displayName}</strong>
                <p className="tlg-v7-country-line">
                  <CountryFlag countryCode={player?.country_code} countryName={countryName} width={20} height={15} />
                  <span>{t('overviewPage.extra.worldLabel', {
                    country: countryName,
                    world: player?.world ?? '—',
                  })}</span>
                </p>
              </div>
            </div>
          </div>
        </div>
      </section>

      <CareerLocationPreview />
      <SeasonTransitionNotice variant="dashboard" />
      <Season2Week1PreRegistration />
      {error && <div className="tlg-overview-alert error">{error}</div>}
      {loading && !dashboard ? <div className="tlg-overview-loading">{t('overviewPage.loading')}</div> : null}

      {dashboard && (
        <div className="tlg-overview-dashboard">

          <section className={`tlg-overview-panel tlg-overview-ranking-protection${rankingProtectionOpen ? ' is-open' : ''}`}>
            <div className="tlg-overview-ranking-protection-head">
              <div className="tlg-overview-ranking-protection-copy">
                <span>{t('overviewPage.premiumProtection')}</span>
                <h3>{t('overviewPage.upcomingExpirations')}</h3>
                <p>{t('overviewPage.protectionIntro')}</p>
              </div>
              {rankingProtection?.premium ? (
                <button
                  type="button"
                  className="tlg-overview-ranking-protection-toggle"
                  aria-expanded={rankingProtectionOpen}
                  onClick={() => setRankingProtectionOpen((current) => !current)}
                >
                  {rankingProtectionOpen ? t('overviewPage.minimize') : t('overviewPage.expand')}
                  {rankingProtectionOpen ? <ChevronUp size={15} /> : <ChevronDown size={15} />}
                </button>
              ) : (
                <span className="tlg-overview-premium-lock"><LockKeyhole size={14} /> Premium</span>
              )}
            </div>

            {!rankingProtection?.premium ? (
              <div className="tlg-overview-ranking-protection-locked">
                <LockKeyhole size={17} />
                <div>
                  <strong>{t('overviewPage.protectionPremium')}</strong>
                  <span>{t('overviewPage.protectionPremiumBody')}</span>
                </div>
              </div>
            ) : rankingProtectionOpen ? (
              rankingProtection.contributions.length ? (
                <div className="tlg-overview-ranking-protection-list">
                  {rankingProtection.contributions.slice(0, 5).map((item) => (
                    <article key={item.contribution_id}>
                      <div>
                        <span>{item.next_edition_scheduled ? t('overviewPage.defendingPoints') : t('overviewPage.scheduledExpiration')}</span>
                        <strong>{item.tournament_name}</strong>
                        <small>{item.source_result_label}</small>
                      </div>
                      <div className="points">
                        <strong>{t('overviewPage.pointsShort', { points: formatNumber(item.ranking_points) })}</strong>
                        <small>{t('overviewPage.gameDays', { count: item.days_remaining })}</small>
                      </div>
                      <div className="expires">
                        <span>{t('overviewPage.expires')}</span>
                        <strong>{t('overviewPage.seasonAndWeek', { season: item.expiration_season, week: item.expiration_week })}</strong>
                        <small>{t('overviewPage.monthAndDay', { month: item.expiration_month, day: item.expiration_day })}</small>
                      </div>
                    </article>
                  ))}
                </div>
              ) : (
                <div className="tlg-overview-ranking-protection-empty">{t('overviewPage.noExpirations')}</div>
              )
            ) : null}
          </section>

          <section className="tlg-overview-primary-grid">
            <NextTournamentCard tournament={dashboard.next_tournament} match={dashboard.next_match} />
            <LatestResultCard result={dashboard.latest_result} />
          </section>

          <section className="tlg-overview-secondary-grid">
            <FinanceCard finance={dashboard.finance} transactions={latestFinance} />
            <TodayTournamentsCard tournaments={todayTournaments} seasonWeek={dashboard.game_day.season_week} />
          </section>

          <section className="tlg-overview-three-grid">
            <PlayerFormCard stats={dashboard.season_stats} />
            <ReadinessCard training={dashboard.training} />
            <OperationsCard dashboard={dashboard} />
          </section>

          <section className="tlg-overview-news-grid">
            <GameNewsCard items={gameNews} />
            <PrivateLifeOverviewCard key={dashboard.player.id} playerId={dashboard.player.id} />
          </section>

          <section className="tlg-overview-quick-panel">
            <div className="tlg-overview-panel-head">
              <div><span>{t('overviewPage.quickAccess')}</span><h3>{t('overviewPage.careerOperations')}</h3></div>
            </div>
            <div className="tlg-overview-quick-grid">
              <QuickLink to="/game/calendar" icon={<CalendarDays size={16} />} title={t('overviewPage.calendar')} subtitle={t('overviewPage.calendarSubtitle')} />
              <QuickLink to="/game/training" icon={<Dumbbell size={16} />} title={t('overviewPage.training')} subtitle={t('overviewPage.trainingSubtitle')} />
              <QuickLink to="/game/finance" icon={<CircleDollarSign size={16} />} title={t('overviewPage.finance')} subtitle={t('overviewPage.financeSubtitle')} />
              <QuickLink to="/game/equipment" icon={<ShoppingBag size={16} />} title={t('overviewPage.equipment')} subtitle={t('overviewPage.equipmentSubtitle')} />
              <QuickLink to="/game/tennis-club" icon={<Users size={16} />} title={t('overviewPage.tennisClub')} subtitle={t('overviewPage.tennisClubSubtitle')} />
              <QuickLink to="/game/statistics" icon={<Activity size={16} />} title={t('overviewPage.statistics')} subtitle={t('overviewPage.statisticsSubtitle')} />
            </div>
          </section>
        </div>
      )}
    </GameLayout>
  )
}

type MatchStartSchedule = {
  matchId: string
  season: number
  week: number
  day: number
  minute: number | null
  status: string
}

function NextMatchCountdown({ match }: { match: NonNullable<NextMatch> }) {
  const { t } = useTranslation()
  const { formatRealDate } = useLocalization()
  const clock = useGameClock()
  const refreshClock = clock.refresh
  const [schedule, setSchedule] = useState<MatchStartSchedule | null>(null)
  useEffect(() => {
    let cancelled = false
    let sequence = 0
    const load = async () => {
      const current = ++sequence
      const [draw, detail] = await Promise.all([
        supabase.rpc(match.discipline === 'doubles' ? 'get_tournament_doubles_draw_v1' : 'get_tournament_draw_v1', { p_competition_id: match.competition_id }),
        supabase.rpc('get_tournament_detail_v1', { p_competition_id: match.competition_id }),
      ])
      if (cancelled || current !== sequence) return
      const row = (draw.data ?? []).find((item: { match_id: string }) => item.match_id === match.match_id)
      const event = Array.isArray(detail.data) ? detail.data[0] : detail.data
      if (draw.error || detail.error || !row || !event || !Number.isInteger(Number(event.season_number))) {
        setSchedule(null)
        return
      }
      setSchedule({ matchId: match.match_id, season: Number(event.season_number),
        week: row.scheduled_season_week, day: row.scheduled_day,
        minute: row.scheduled_start_minute, status: row.match_status })
    }
    void load()
    const timer = window.setInterval(() => { void load(); void refreshClock() }, 30000)
    const channel = supabase.channel(`overview-next-match-${match.match_id}`)
      .on('postgres_changes', { event: '*', schema: 'public', table: match.discipline === 'doubles' ? 'tournament_doubles_matches' : 'tournament_matches', filter: `id=eq.${match.match_id}` }, () => void load())
      .subscribe()
    return () => { cancelled = true; window.clearInterval(timer); void supabase.removeChannel(channel) }
  }, [match.match_id, match.competition_id, match.discipline, refreshClock])

  const current = schedule?.matchId === match.match_id ? schedule : null
  let headline = t('overviewPage.matchTimePending', { defaultValue: 'Start time pending' })
  let realTime = ''
  const status = current?.status ?? match.status
  if (status === 'in_progress') {
    headline = t('overviewPage.matchLiveNow', { defaultValue: 'LIVE NOW' })
  } else if (current && !['scheduled', 'in_progress'].includes(current.status)) {
    headline = t('overviewPage.matchStatusChanged', { defaultValue: 'Match status updated' })
  } else if (current && current.minute != null && !clock.loading && !clock.error && clock.speedMultiplier > 0) {
    // Match-start scheduler: each season has 366 days and week 1 starts January 3.
    const target = ((current.season - 1) * 366 + 2 + (current.week - 1) * 7 + current.day - 1) * 86400 + current.minute * 60
    const seconds = Math.ceil((target - clock.totalGameSeconds) / clock.speedMultiplier)
    if (Number.isFinite(seconds)) {
      realTime = formatRealDate(Date.now() + seconds * 1000, { year: 'numeric', month: 'short', day: 'numeric', hour: '2-digit', minute: '2-digit' })
    }
    if (seconds > 0) {
      const hours = Math.floor(seconds / 3600)
      const minutes = Math.floor(seconds % 3600 / 60)
      const remainder = seconds % 60
      headline = [hours, minutes, remainder].map(value => String(value).padStart(2, '0')).join(':')
    } else {
      headline = t('overviewPage.matchAwaitingStart', { defaultValue: 'Awaiting start' })
    }
  } else if (current && !clock.loading && !clock.error && clock.speedMultiplier <= 0) {
    headline = t('overviewPage.matchClockPaused', { defaultValue: 'Game clock paused' })
  }
  return <div className={`tlg-overview-live-countdown${status === 'in_progress' ? ' is-live' : ''}`}>
    <span className="tlg-overview-live-countdown-label">{status === 'in_progress' ? t('overviewPage.liveMatch', { defaultValue: 'Live match' }) : (match.discipline === 'doubles' ? t('overviewPage.nextMatch') : t('overviewPage.nextLiveMatch'))}</span>
    <strong className="tlg-overview-live-countdown-value">{headline}</strong>
    {realTime && <small>{realTime}</small>}
  </div>
}

function NextTournamentCard({ tournament, match }: { tournament: NextTournament; match: NextMatch }) {
  const { t } = useTranslation()
  const { localeTag } = useLocalization()
  const doublesMatch = match?.discipline === 'doubles'
  const hasNextMatch = Boolean(match?.match_id && (doublesMatch || (match.opponent_id && (match.opponent_first_name?.trim() || match.opponent_last_name?.trim()))))
  const singlesLabel = t('tournamentDoublesPage.singles')
  const doublesLabel = t('tournamentDoublesPage.doubles')
  const tournamentDiscipline = tournament?.discipline === 'both' ? `${singlesLabel} & ${doublesLabel}` : tournament?.discipline === 'doubles' ? doublesLabel : singlesLabel
  const hasSingles = tournament?.discipline !== 'doubles'
  const hasDoubles = tournament?.discipline === 'doubles' || tournament?.discipline === 'both'
  const matchTime = match?.scheduled_start_minute == null ? null : `${String(Math.floor(match.scheduled_start_minute / 60)).padStart(2, '0')}:${String(match.scheduled_start_minute % 60).padStart(2, '0')}`
  const matchDate = match ? monthDayFromDayOfSeason(competitionWeekStartDayOfSeason(match.season_week) + match.day - 1) : null
  const matchDateLabel = matchDate ? new Intl.DateTimeFormat(localeTag, { month: 'long', day: 'numeric', timeZone: 'UTC' }).format(new Date(Date.UTC(2020, matchDate.monthIndex, matchDate.day))) : null
  const courtLabel = match?.court_number ? t('tournamentDoublesPage.scheduleStatus.court', { court: match.court_number }) : null
  const matchLabel = match?.status === 'in_progress' ? t('overviewPage.liveMatch', { defaultValue: 'Live match' }) : t('overviewPage.nextMatch')
  const surface = tournament?.surface?.toLowerCase()
  const surfaceLabel = surface === 'hard'
    ? t('overviewPage.surface.hard')
    : surface === 'clay'
      ? t('overviewPage.surface.clay')
      : surface === 'grass'
        ? t('overviewPage.surface.grass')
        : titleCase(tournament?.surface)
  const upcomingLabel = tournament && hasNextMatch
    ? `${t('overviewPage.nextTournament')} · ${matchLabel}`
    : tournament ? t('overviewPage.nextTournament') : matchLabel

  return (
    <article className="tlg-overview-panel tlg-overview-next-card tlg-overview-next-card-refined">
      <div className="tlg-overview-panel-head">
        <div className="tlg-overview-next-title-group">
          <span>{upcomingLabel}</span>
          <div className="tlg-overview-next-heading">
            <h3>{tournament?.tournament_name ?? match?.tournament_name ?? t('overviewPage.noTournament')}</h3>

          </div>
        </div>
      </div>
      {tournament || hasNextMatch ? (
        <div className="tlg-overview-next-body tlg-overview-next-body-refined">
          <div className={`tlg-overview-next-dashboard tlg-overview-next-dashboard-text-only${!tournament || !hasNextMatch ? ' is-single' : ''}`}>
            {tournament && (
              <section className="tlg-overview-next-tournament-summary" aria-label={t('overviewPage.nextTournament')}>
                <div className="tlg-overview-tournament-section-heading">
                  <strong className="tlg-overview-upcoming-section-label">{t('overviewPage.nextTournament')}</strong>
                  <div className="tlg-overview-event-meta">
                    <CountryFlag countryCode={tournament.country_code} width={24} height={16} />
                    <span>{tournament.city}</span><b>{tournamentDiscipline}</b><b>{categoryLabel(tournament.category_code)}</b><b>{surfaceLabel}</b><b>{t('overviewPage.week', { week: tournament.season_week })}</b>
                  </div>
                </div>
                {hasSingles && <>{hasDoubles && <strong>{singlesLabel}</strong>}<NextTournamentExtras tournament={tournament} hideArtwork /></>}
                {hasDoubles && <>{hasSingles && <strong>{doublesLabel}</strong>}<NextDoublesTournamentExtras tournament={tournament} /></>}
              </section>
            )}
            {hasNextMatch && match && (
              <section className="tlg-overview-next-opponent-card" aria-label={matchLabel}>
                <div className="tlg-overview-match-section-heading">
                  <strong className="tlg-overview-upcoming-section-label">{matchLabel}</strong>
                  <CountryFlag countryCode={match.country_code} width={24} height={16} />
                  <strong className="tlg-overview-match-tournament-name">{match.tournament_name} · {doublesMatch ? doublesLabel : singlesLabel}</strong>
                </div>
                <div className="tlg-overview-upcoming-match-main">
                  <Link className="tlg-overview-match-box tlg-overview-upcoming-match-box" to={`/game/tournaments/${match.competition_id}${doublesMatch ? '/doubles' : `?match=${encodeURIComponent(match.match_id)}`}`} aria-label={t('overviewPage.openNextMatch', { defaultValue: 'Open next match' })}>
                    <div className="tlg-overview-match-topline">
                      <div className="tlg-overview-next-opponent-label">{matchLabel} · {match.round_label}</div>
                      <NextMatchCountdown match={match} />
                    </div>
                    <div className="tlg-overview-upcoming-match-content">
                      <div className="tlg-overview-upcoming-match-opponent">
                        {doublesMatch ? <>
                          {match.partner_name && <small>{t('tournamentDoublesPage.partner')}: {match.partner_name}</small>}
                          <div className="opponent tlg-overview-doubles-opponents"><span>{t('overviewPage.versus')}</span>{match.opponent_players?.length === 2 ? <div className="tlg-overview-doubles-player-list">{match.opponent_players.map((opponent,index) => <span className="tlg-overview-doubles-player" key={opponent.id}>{index > 0 && <span className="tlg-overview-doubles-separator" aria-hidden="true">/</span>}<CountryFlag countryCode={opponent.country_code} width={22} height={15} /><strong>{opponent.name}</strong></span>)}</div> : <strong>{match.opponent_team_name || '—'}</strong>}</div>
                        </> : <div className="opponent"><span>{t('overviewPage.versus')}</span><CountryFlag countryCode={match.opponent_country_code} width={22} height={15} /><strong>{match.opponent_first_name} {match.opponent_last_name}</strong></div>}
                        <small>{t('overviewPage.tournamentDay')}: {t('overviewPage.week', { week: match.season_week })} · {t('overviewPage.day', { day: match.day })}{matchDateLabel && ` · ${matchDateLabel}`}{matchTime && ` · ${matchTime}`}{courtLabel && ` · ${courtLabel}`}</small>
                      </div>
                    </div>
                  </Link>
                </div>
              </section>
            )}
          </div>
          <div className="tlg-overview-next-actions">
            <Link to="/game/schedule">{t('overviewPage.prepareTournament')}</Link>
            <Link to="/game/calendar">{t('overviewPage.viewCalendar')}</Link>
            {tournament && hasSingles && <Link className="tlg-overview-link tlg-overview-next-tournament-link" to={`/game/tournaments/${tournament.competition_id}`}>
              {t('overviewPage.tournamentDetails')}{hasDoubles && ` · ${singlesLabel}`} <ChevronRight size={14} />
            </Link>}
            {tournament && hasDoubles && <Link className="tlg-overview-link tlg-overview-next-tournament-link" to={`/game/tournaments/${tournament.competition_id}/doubles`}>
              {t('overviewPage.tournamentDetails')}{hasSingles && ` · ${doublesLabel}`} <ChevronRight size={14} />
            </Link>}
            {!tournament && match && hasNextMatch && <Link className="tlg-overview-link tlg-overview-next-tournament-link" to={`/game/tournaments/${match.competition_id}${doublesMatch ? '/doubles' : ''}`}>
              {t('overviewPage.tournamentDetails')} <ChevronRight size={14} />
            </Link>}
          </div>
        </div>
      ) : <EmptyCard text={t('overviewPage.noActiveEntry')} />}
    </article>
  )
}

function LatestResultCard({ result }: { result: LatestResult }) {
  const { t, i18n } = useTranslation()
  const doubles = result?.discipline === 'doubles'
  const tournamentPath = result ? `/game/tournaments/${result.competition_id}${doubles ? '/doubles' : ''}` : ''
  // The aggregate is always ordered from the current player's perspective.
  const playedSets = result?.sets.filter(set => Number.isInteger(set.player1_games) && Number.isInteger(set.player2_games) && set.player1_games !== set.player2_games) ?? []
  const setsWon = playedSets.filter(set => result?.player_side === 1 ? set.player1_games > set.player2_games : set.player2_games > set.player1_games).length
  const matchScore = playedSets.length > 0 ? `${setsWon}:${playedSets.length - setsWon}` : result?.match_score ?? null

  return (
    <article className="tlg-overview-panel tlg-overview-result-card tlg-overview-result-card-refined">
      <div className="tlg-overview-panel-head"><div className="tlg-overview-result-title-group"><span>{t('overviewPage.previousResult')}</span><h3>{t('overviewPage.latestMatch')}</h3></div></div>
      {result ? (
        <div className="tlg-overview-result-body tlg-overview-result-body-refined">
          <div className="tlg-overview-result-layout tlg-overview-result-layout-text-only">
            <div className="tlg-overview-result-main">
              <div className="tournament tlg-overview-previous-tournament-row"><CountryFlag countryCode={result.country_code} width={24} height={16} /><div><strong>{result.tournament_name}</strong><span>{t(doubles ? 'tournamentDoublesPage.doubles' : 'tournamentDoublesPage.singles')} · {result.round_label} · {result.city}</span></div><span className="tlg-overview-result-outcome">{matchScore && <strong className="tlg-overview-result-total">{matchScore}</strong>}<span className={`tlg-overview-result-badge ${result.won ? 'win' : 'loss'}`}>{result.won ? t('overviewPage.win') : t('overviewPage.loss')}</span></span></div>
              <div className="tlg-overview-match-box tlg-overview-latest-match-box">
                <Link className="tlg-overview-latest-match-link" to={`${tournamentPath}?match=${encodeURIComponent(result.match_id)}`}>
                {result.sets.length > 0 ? (
                  <div className="tlg-overview-set-scores">
                    {[...result.sets].sort((a, b) => a.set_number - b.set_number).map(set => (
                      <div className="tlg-overview-set-score" key={set.set_number}>
                        <span className="tlg-overview-set-label">{set.match_tiebreak ? 'MTB' : t('overviewPage.resultSetLabel', { number: (i18n.resolvedLanguage ?? i18n.language).split('-')[0] === 'en' ? setOrdinal(set.set_number) : set.set_number })}</span>
                        <strong>{result.player_side === 1 ? `${set.player1_games}-${set.player2_games}` : `${set.player2_games}-${set.player1_games}`}</strong>
                      </div>
                    ))}
                  </div>
                ) : <div className="score">{t('overviewPage.resultRecorded')}</div>}
                </Link>
                {doubles && result.partner_name && <div className="tlg-overview-result-partner">{t('tournamentDoublesPage.partner')}: <strong>{result.partner_name}</strong></div>}
                {doubles ? <div className="opponent tlg-overview-doubles-opponents"><span>{t('overviewPage.versus')}</span><div className="tlg-overview-doubles-player-list">{result.opponent_players?.map((opponent,index) => <span className="tlg-overview-doubles-player" key={opponent.id}>{index > 0 && <span className="tlg-overview-doubles-separator" aria-hidden="true">/</span>}<CountryFlag countryCode={opponent.country_code} width={22} height={15} /><Link to={`/game/players/${opponent.id}`}>{opponent.name}</Link></span>)}</div></div> : <div className="opponent"><span>{t('overviewPage.versus')}</span><CountryFlag countryCode={result.opponent_country_code} width={22} height={15} />{result.opponent_id && <Link to={`/game/players/${result.opponent_id}`}>{result.opponent_first_name} {result.opponent_last_name}</Link>}</div>}
              </div>
            </div>
          </div>
          <Link className="tlg-overview-link tlg-overview-result-bottom-link" to={tournamentPath}>{t('overviewPage.tournamentDetails')} <ChevronRight size={14} /></Link>
        </div>
      ) : <EmptyCard text={t('overviewPage.noCompletedMatch')} />}
    </article>
  )
}

function FinanceCard({ finance, transactions }: { finance: FinanceSummary; transactions: FinanceTransaction[] }) {
  const { t } = useTranslation()
  const { formatCurrency } = useLocalization()
  const money = (value: number | null | undefined) => formatCurrency(Math.round(Number(value) || 0), 'USD')

  return (
    <article className="tlg-overview-panel">
      <div className="tlg-overview-panel-head"><div><span>{t('overviewPage.financeEyebrow')}</span><h3>{t('overviewPage.careerMoney')}</h3></div><Link className="tlg-overview-link" to="/game/finance">{t('overviewPage.finance')} <ChevronRight size={14} /></Link></div>
      <div className="tlg-overview-finance-summary">
        <div><span>{t('overviewPage.balance')}</span><strong>{money(finance.balance)}</strong></div>
        <div><span>{t('overviewPage.seasonIncome')}</span><strong className="positive">{money(finance.season_income)}</strong></div>
        <div><span>{t('overviewPage.seasonExpenses')}</span><strong className="negative">{money(finance.season_expenses)}</strong></div>
        <div><span>{t('overviewPage.net')}</span><strong>{money(finance.season_net)}</strong></div>
      </div>
      <div className="tlg-overview-mini-list">
        {transactions.length ? transactions.map((transaction) => <div key={transaction.id}><span>{transaction.description}</span><strong className={transaction.amount >= 0 ? 'positive' : 'negative'}>{transaction.amount >= 0 ? '+' : '−'}{money(Math.abs(transaction.amount))}</strong></div>) : <p>{t('overviewPage.noTransactions')}</p>}
      </div>
      <RecentFinanceTrends finance={finance} transactions={transactions} />
      {finance.upcoming_commitments?.[0] && <div className="tlg-overview-commitment"><span>{t('overviewPage.nextCommitment')}</span><strong>{finance.upcoming_commitments[0].description}</strong><b>−{money(finance.upcoming_commitments[0].amount)}</b></div>}
    </article>
  )
}

function RecentFinanceTrends({ finance }: { finance: FinanceSummary; transactions: FinanceTransaction[] }) {
  const { t } = useTranslation()
  const { formatCurrency } = useLocalization()

  // A comparative snapshot of actual values, not an invented historical series.
  const entries = [
    { key: 'balance', label: t('overviewPage.balance'), value: Number(finance.balance) || 0, color: '#277fae' },
    { key: 'income', label: t('overviewPage.seasonIncome'), value: Number(finance.season_income) || 0, color: '#17865b' },
    { key: 'expenses', label: t('overviewPage.seasonExpenses'), value: Number(finance.season_expenses) || 0, color: '#ce655b' },
    { key: 'net', label: t('overviewPage.net'), value: Number(finance.season_net) || 0, color: '#478da8' },
  ]
  const max = Math.max(1, ...entries.map((item) => Math.abs(item.value)))

  return <div className="tlg-overview-finance-bars">
    {entries.map(({ key, label, value, color }) => <div className="tlg-overview-finance-bar" key={key}>
      <div className="tlg-overview-finance-bar-label">
        <span>{label}</span>
        <strong>{formatCurrency(Math.round(value), 'USD')}</strong>
      </div>
      <div className="tlg-overview-finance-track" role="meter" aria-label={label}
        aria-valuemin={0} aria-valuemax={Math.round(max)} aria-valuenow={Math.round(Math.abs(value))}>
        <span style={{ width: `${Math.min(100, (Math.abs(value) / max) * 100)}%`, backgroundColor: color }} />
      </div>
    </div>)}
  </div>
}

function TodayTournamentsCard({ tournaments, seasonWeek }: { tournaments: TodayTournament[]; seasonWeek: number }) {
  const { t } = useTranslation()
  return (
    <article className="tlg-overview-panel">
      <div className="tlg-overview-panel-head"><div><span>{t('overviewPage.todayEyebrow')}</span><h3>{t('overviewPage.todayTournaments')}</h3><p>{t('overviewPage.eventsActive', { week: seasonWeek })}</p></div><Link className="tlg-overview-link" to="/game/calendar">{t('overviewPage.calendar')} <ChevronRight size={14} /></Link></div>
      <div className="tlg-overview-tournament-list">
        {tournaments.length ? tournaments.map((tournament) => {
          const surface = tournament.surface?.toLowerCase()
          const surfaceLabel = surface === 'hard'
            ? t('overviewPage.surface.hard')
            : surface === 'clay'
              ? t('overviewPage.surface.clay')
              : surface === 'grass'
                ? t('overviewPage.surface.grass')
                : titleCase(tournament.surface)

          return (
            <Link to={`/game/tournaments/${tournament.competition_id}`} key={tournament.competition_id}>
              <CountryFlag countryCode={tournament.country_code} width={22} height={15} />
              <div><strong>{tournament.tournament_name}</strong><span>{tournament.city} · {categoryLabel(tournament.category_code)}</span></div>
              <b>{surfaceLabel}</b>
            </Link>
          )
        }) : <EmptyCard text={t('overviewPage.noActiveTournaments')} />}
      </div>
    </article>
  )
}

function PlayerFormCard({ stats }: { stats: SeasonStats }) {
  const { t } = useTranslation()
  const { formatNumber, localeTag } = useLocalization()

  return (
    <article className="tlg-overview-panel tlg-overview-compact-panel">
      <div className="tlg-overview-panel-head"><div><span>{t('overviewPage.playerStatistics')}</span><h3>{t('overviewPage.seasonForm')}</h3></div><Link className="tlg-overview-link" to="/game/statistics">{t('overviewPage.stats')} <ChevronRight size={14} /></Link></div>
      <div className="tlg-overview-record"><strong>{stats.wins}-{stats.losses}</strong><span>{t('overviewPage.wins', { rate: stats.win_pct.toLocaleString(localeTag, { maximumFractionDigits: 1 }) })}</span></div>
      <div className="tlg-overview-stat-grid">
        <SmallStat label={t('overviewPage.matches')} value={formatNumber(stats.matches)} />
        <SmallStat label={t('overviewPage.titles')} value={formatNumber(stats.titles)} />
        <SmallStat label={t('overviewPage.aces')} value={formatNumber(stats.aces)} />
        <SmallStat label={t('overviewPage.winners')} value={formatNumber(stats.winners)} />
        <SmallStat label={t('overviewPage.unforcedErrors')} value={formatNumber(stats.unforced_errors)} />
        <SmallStat label={t('overviewPage.pointsWon')} value={formatNumber(stats.total_points_won)} />
      </div>
    </article>
  )
}

function ReadinessCard({ training }: { training: TrainingSummary }) {
  const { t } = useTranslation()
  const values = [
    [t('overviewPage.fatigue'), training.skills?.fatigue ?? 0, true],
    [t('overviewPage.sharpness'), training.skills?.sharpness ?? 0, false],
    [t('overviewPage.morale'), training.skills?.morale ?? 0, false],
    [t('overviewPage.confidence'), training.skills?.confidence ?? 0, false],
    [t('overviewPage.focus'), training.skills?.focus ?? 0, false],
  ] as const

  return (
    <article className="tlg-overview-panel tlg-overview-compact-panel">
      <div className="tlg-overview-panel-head"><div><span>{t('overviewPage.readiness')}</span><h3>{t('overviewPage.trainingCondition')}</h3></div><Link className="tlg-overview-link" to="/game/training">{t('overviewPage.training')} <ChevronRight size={14} /></Link></div>
      <div className="tlg-overview-readiness-status"><span>{titleCase(training.activity_type)}</span><strong>{training.eligible ? t('overviewPage.trainingAvailable') : training.block_reason ?? t('overviewPage.trainingUnavailable')}</strong></div>
      <div className="tlg-overview-bars">
        {values.map(([label, value, inverse]) => <MetricBar key={label} label={label} value={value} inverse={inverse} />)}
      </div>
      <div className="tlg-overview-plan"><span>{t('overviewPage.currentPlan')}</span><strong>{titleCase(training.plan?.training_type)}</strong><small>{training.plan?.focus_attribute ? `${t('overviewPage.focusLabel', { value: titleCase(training.plan.focus_attribute) })} · ` : ''}{titleCase(training.plan?.intensity)}</small></div>
    </article>
  )
}

function OperationsCard({ dashboard }: { dashboard: OverviewDashboard }) {
  const { t } = useTranslation()
  const { formatCurrency } = useLocalization()
  const loadout = dashboard.equipment?.loadout
  const money = (value: number | null | undefined) => formatCurrency(Math.round(Number(value) || 0), 'USD')

  return (
    <article className="tlg-overview-panel tlg-overview-compact-panel tlg-overview-operations-card">
      <div className="tlg-overview-panel-head"><div><span>{t('overviewPage.careerOperationsEyebrow')}</span><h3>{t('overviewPage.equipment')} & {t('overviewPage.staff')}</h3></div></div>
      <OperationRow icon={<ShoppingBag size={15} />} title={t('overviewPage.equipment')} detail={loadout?.racket ? `${loadout.racket.item.brand} ${loadout.racket.item.model}` : t('overviewPage.noRacket')} to="/game/equipment" />
      <Link to="/game/equipment" className="tlg-overview-equipment-conditions">
        {([
          [t('equipmentPage.categories.racket'), loadout?.racket] as const,
          [t('equipmentPage.categories.shoes'), loadout?.shoes] as const,
          [t('equipmentPage.categories.apparel'), loadout?.apparel] as const,
          ...EQUIPMENT_ACCESSORY_ORDER.map(kind => [t(`equipmentPage.accessories.${kind}`), loadout?.accessories?.find(entry => entry.accessory_kind === kind)] as const),
        ]).map(([label, slot]) => {
          const value = equipmentCondition(slot)
          return <div key={label} title={slot ? `${slot.item.brand} ${slot.item.model}` : t('equipmentPage.ui.summary.notEquipped')}>
            <span>{label}</span>
            <div className="tlg-equipment-condition-track" role="meter" aria-label={label} aria-valuemin={0} aria-valuemax={100} aria-valuenow={value ?? undefined} aria-valuetext={value === null ? t('equipmentPage.ui.summary.notEquipped') : equipmentConditionText(value)}>
              <i className={value !== null && value < 20 ? 'critical' : value !== null && value < 50 ? 'warning' : ''} style={{ width: `${value ?? 0}%` }} />
            </div>
          </div>
        })}
      </Link>
      <OperationRow icon={<Users size={15} />} title={t('overviewPage.staff')} value={t('overviewPage.weeklyPayrollShort', { amount: money(dashboard.staff.weekly_payroll) })} to="/game/staff" />
    </article>
  )
}

function GameNewsCard({ items }: { items: GameNewsItem[] }) {
  const { t } = useTranslation()
  return (
    <article className="tlg-overview-panel tlg-overview-game-news-card">
      <div className="tlg-overview-panel-head"><div><span>{t('overviewPage.gameNews')}</span><h3>{t('overviewPage.latestTourResults')}</h3><p>{t('overviewPage.gameNewsIntro')}</p></div></div>
      <div className="tlg-overview-news-list">
        {items.length ? items.slice(0, 5).map((item) => {
          const sets = [...(item.sets ?? [])].sort((a, b) => a.set_number - b.set_number)
          const winnerSets = sets.filter(set => set.winner_games > set.loser_games).length
          const loserSets = sets.filter(set => set.loser_games > set.winner_games).length
          const content = (
            <>
              <div className="winner tlg-tour-player"><CountryFlag countryCode={item.winner_country_code} width={18} height={12} /><strong title={`${item.winner_first_name} ${item.winner_last_name}`}>{item.winner_first_name} {item.winner_last_name}</strong></div>
              <span className="tlg-tour-divider" aria-hidden="true">–</span>
              <div className="tlg-tour-player"><CountryFlag countryCode={item.loser_country_code} width={18} height={12} /><strong title={`${item.loser_first_name} ${item.loser_last_name}`}>{item.loser_first_name} {item.loser_last_name}</strong></div>
              <div className="tlg-tour-score">
                {sets.length ? <><strong>{winnerSets}-{loserSets}</strong><span>({sets.map(set => `${set.winner_games}-${set.loser_games}`).join(', ')})</span></> : <span>{t('overviewPage.resultRecorded')}</span>}
              </div>
              <small title={`${item.tournament_name} · ${item.round_label}`}>{item.tournament_name} · {item.round_label}</small>
            </>
          )
          return item.competition_id ? (
            <Link key={item.match_id} className="tlg-overview-news-row tlg-tour-result-link" to={`/game/tournaments/${item.competition_id}?match=${encodeURIComponent(item.match_id)}`}>
              {content}
            </Link>
          ) : <div key={item.match_id} className="tlg-overview-news-row tlg-tour-result-link">{content}</div>
        }) : <EmptyCard text={t('overviewPage.noTourMatches')} />}
      </div>
      <RealWorldTennisNews />
    </article>
  )
}

function SmallStat({ label, value }: { label: string; value: string }) {
  return <div><span>{label}</span><strong>{value}</strong></div>
}

function MetricBar({ label, value, inverse = false }: { label: string; value: number; inverse?: boolean }) {
  const bounded = Math.max(0, Math.min(100, Number(value) || 0))
  return <div><div><span>{label}</span><strong>{Math.round(bounded)}</strong></div><div className={`bar${inverse ? ' inverse' : ''}`}><i style={{ width: `${bounded}%` }} /></div></div>
}

function OperationRow({ icon, title, value, detail, to }: { icon: ReactNode; title: string; value?: string; detail?: string; to: string }) {
  return <Link className="tlg-overview-operation" to={to}><span className="icon">{icon}</span><div><strong>{title}</strong>{detail && <small>{detail}</small>}</div>{value && <b>{value}</b>}<ChevronRight size={14} /></Link>
}

function EmptyCard({ text }: { text: string }) {
  return <div className="tlg-overview-empty"><CalendarDays size={20} /><span>{text}</span></div>
}

function QuickLink({ to, icon, title, subtitle }: { to: string; icon: ReactNode; title: string; subtitle: string }) {
  return (
    <Link to={to} className="tlg-overview-quick-link">
      <span>{icon}</span><div><strong>{title}</strong><small>{subtitle}</small></div><ChevronRight size={14} />
    </Link>
  )
}
