import {
  ArrowLeft,
  CheckCircle2,
  Clock3,
  MapPin,
  Send,
  UserMinus,
  UserPlus,
  XCircle,
} from 'lucide-react'
import { useCallback, useEffect, useMemo, useState } from 'react'
import * as Dialog from '@radix-ui/react-dialog'
import { readCompletedDoublesScore } from '../../lib/doublesCompletedScore.mjs'
import { readDoublesReplay } from '../../lib/doublesReplay.mjs'
import { useTranslation, type TFunction } from 'react-i18next'
import { Link, useParams, useSearchParams } from 'react-router'

import { useAuth } from '../../auth/AuthContext'
import { useLocalization } from '../../i18n/LocalizationProvider'
import CountryFlag from '../../components/common/CountryFlag'
import DoublesMatchTacticPanel from '../../components/tournament/DoublesMatchTacticPanel'
import GameLayout from '../../components/layout/GameLayout'
import usePlayerAvatarUrl from '../../hooks/usePlayerAvatarUrl'
import {
  MONTHS,
  formatCompetitionWeekDay,
  formatCompetitionWeekRange,
} from '../../lib/competitionCalendar'
import { supabase } from '../../lib/supabase'
import '../../styles/tournament-detail.css'
import '../../styles/tournament-detail-schedule.css'
import '../../styles/tournament-detail-v2.css'
import '../../styles/tournament-logo.css'
import '../../styles/tournament-live-draw.css'
import '../../styles/tournament-match-modal-expanded.css'
import '../../styles/tournament-match-replay.css'
import '../../styles/tournament-match-replay-score-v2.css'
import '../../styles/tournament-doubles.css'
import '../../styles/shared-segmented-tabs.css'
import '../../styles/tournament-entry-lifecycle.css'


const SURFACE_IMAGES: Record<'hard' | 'clay' | 'grass', string> = {
  hard: 'https://cwfznmroiqcyhfkfcrow.supabase.co/storage/v1/object/sign/Admin/Branding/hard.png?token=eyJraWQiOiJmYWIyM2E5ZS02NDA1LTQxNjUtODVmNC0wNzZjZjA4NDgyYmQiLCJhbGciOiJIUzUxMiJ9.eyJ1cmwiOiJBZG1pbi9CcmFuZGluZy9oYXJkLnBuZyIsInNjb3BlIjoiZG93bmxvYWQiLCJpYXQiOjE3ODgxODM3MTgsImV4cCI6NDkxMDI0NzcxOH0.A8nFMfrv24zncDCqjuE5PihskAwMLdak04-Qz64_2ksvFiHfzDpunlMMdcGqy9IDh-qPQCfoFe5HP0Hu9pcfow',
  grass: 'https://cwfznmroiqcyhfkfcrow.supabase.co/storage/v1/object/sign/Admin/Branding/grass.png?token=eyJraWQiOiJmYWIyM2E5ZS02NDA1LTQxNjUtODVmNC0wNzZjZjA4NDgyYmQiLCJhbGciOiJIUzUxMiJ9.eyJ1cmwiOiJBZG1pbi9CcmFuZGluZy9ncmFzcy5wbmciLCJzY29wZSI6ImRvd25sb2FkIiwiaWF0IjoxNzg4MTgzNzM2LCJleHAiOjQ5MTAyNDc3MzZ9.wENm_84C6GKo4fyTBxTsJ04OiNa8SZwLrEIxACdxJQN5D8EQDd6WhiRVDUbM5pwqQPgrovW009ULGRV92alrOQ',
  clay: 'https://cwfznmroiqcyhfkfcrow.supabase.co/storage/v1/object/sign/Admin/Branding/clay.png?token=eyJraWQiOiJmYWIyM2E5ZS02NDA1LTQxNjUtODVmNC0wNzZjZjA4NDgyYmQiLCJhbGciOiJIUzUxMiJ9.eyJ1cmwiOiJBZG1pbi9CcmFuZGluZy9jbGF5LnBuZyIsInNjb3BlIjoiZG93bmxvYWQiLCJpYXQiOjE3ODgxODM3NTUsImV4cCI6NDkxMDI0Nzc1NX0.8AJ27KTGHBvo0Sf4xnNqHv8KXY9Sh2lVo7Fi1mbjtPY_Wi7_hqAVkFkC8GfiYbhN5mS3d4QI03HWyQ5wT9PVpA',
}


interface TournamentScheduleSlot {
  season_week: number
  calendar_month: number
  month_week: number
  phase: 'full' | 'qualification' | 'main_draw'
  slot_order: number
}

interface TournamentDetailRow {
  competition_id: string
  world: 'ATP' | 'WTA'
  season_number: number
  tournament_name: string
  city: string
  country_code: string
  country_name: string
  category_code: string
  category_label: string
  surface: 'hard' | 'clay' | 'grass'
  environment: 'indoor' | 'outdoor'
  logo_url: string | null
  schedule_slots: TournamentScheduleSlot[]
}

interface DoublesDayPlan {
  day: number
  date: string
  activity: string
  kind: 'main' | 'preparation'
}

interface GameMoment {
  season: number
  month: number
  day: number
  hour: number
  minute: number
  game_second: number
}

interface DoublesRewardRow {
  stage_code: string
  stage_label: string
  ranking_points: number
  team_prize_usd: number
  player_prize_usd: number
}

interface DoublesCore {
  world: 'ATP' | 'WTA'
  enabled: boolean
  draw_size: number
  qualification_capacity?: number
  qualifier_slots?: number
  minimum_teams: number
  confirmed_teams: number
  draw_published: boolean
  fatigue_multiplier: number
  equipment_wear_multiplier: number
  minimum_recovery_minutes: number
  announced_team_prize_pool_usd: number
  winner_points: number
  reward_rows: DoublesRewardRow[]
}

interface DoublesTimeline {
  phase: 'not_open' | 'marketplace_open' | 'partnership_resolution' | 'entry_locked' | 'draw_locked'
  registration_open: GameMoment
  registration_deadline: GameMoment
  partnership_deadline: GameMoment
  draw_lock: GameMoment
  tournament_start: GameMoment
  tournament_end: GameMoment
  can_create_listing: boolean
  can_send_invitation: boolean
  can_respond_invitation: boolean
  can_cancel_listing: boolean
  can_change_partnership: boolean
  entry_locked: boolean
  draw_locked: boolean
}

interface TournamentInfo {
  competition_id: string
  world: 'ATP' | 'WTA'
  name: string
  city: string
  country_code: string
  surface: string
  category_code: string
}

interface Availability {
  available: boolean
  reason: string
  blocking_tournament?: string
  blocking_city?: string
}

interface MyListing {
  id: string
  status: 'active' | 'cancelled' | 'matched' | 'expired'
  created_at: string
}

interface MyTeam {
  id: string
  status: 'confirmed' | 'active' | 'alternate' | 'eliminated' | 'champion' | 'withdrawn'
  entry_strength: number
  seed_number: number | null
  partner_id: string
  partner_name: string
  partner_country_code: string
  partner_doubles_points: number
}

interface PartnerRow {
  listing_id: string
  player_id: string
  first_name: string
  last_name: string
  country_code: string
  preferred_surface: string | null
  surface_match: boolean
  playing_style: string
  doubles_rank: number | null
  doubles_points: number
  singles_rank: number | null
  singles_points: number
  singles_participation: string
  doubles_events: number
  doubles_titles: number
  is_me: boolean
}

interface InvitationRow {
  id: string
  status: string
  partner_id: string
  partner_name: string
  country_code: string
  created_at: string
  expires_game_second: number
  expires_at_game: GameMoment
  doubles_points: number
}

interface TeamRow {
  id: string
  status: string
  player1_id: string
  player1_name: string
  player1_country_code: string
  player2_id: string
  player2_name: string
  player2_country_code: string
  combined_doubles_points: number
  entry_strength: number
  seed_number: number | null
}

interface DoublesHub {
  competition_id: string
  tournament: TournamentInfo
  core: DoublesCore
  timeline: DoublesTimeline
  availability: Availability
  player_status: string
  my_listing: MyListing | null
  my_team: MyTeam | null
  marketplace: PartnerRow[]
  incoming_invitations: InvitationRow[]
  outgoing_invitations: InvitationRow[]
  teams: TeamRow[]
}

export interface DoublesDrawMatch {
  match_id: string
  round_number: number
  round_label: string
  match_number: number
  bracket_size: number
  scheduled_season_week: number
  scheduled_day: number
  scheduled_start_minute: number | null
  court_number: number | null
  match_status: string
  discipline?: string
  schedule_reason?: string | null
  team1_id: string | null
  team1_player1_id: string | null
  team1_player1_first_name: string | null
  team1_player1_last_name: string | null
  team1_player2_id: string | null
  team1_player2_first_name: string | null
  team1_player2_last_name: string | null
  team2_id: string | null
  team2_player1_id: string | null
  team2_player1_first_name: string | null
  team2_player1_last_name: string | null
  team2_player2_id: string | null
  team2_player2_first_name: string | null
  team2_player2_last_name: string | null
  winner_team_id: string | null
  set_scores?: unknown // optional authoritative completed-match RPC field
}


function titleCase(value: string) {
  return value.charAt(0).toUpperCase() + value.slice(1)
}

function tournamentInitials(name: string) {
  return name
    .split(/\s+/)
    .filter(Boolean)
    .slice(0, 3)
    .map((part) => part[0]?.toUpperCase() ?? '')
    .join('')
}

function phaseLabel(phase: TournamentScheduleSlot['phase'], t: TFunction) {
  return t(`tournamentDoublesPage.phases.${phase}`)
}

function buildDoublesDayPlan(slot: TournamentScheduleSlot, draw: DoublesDrawMatch[], t: TFunction): DoublesDayPlan[] {
  return Array.from({ length: 7 }, (_, index) => {
    const day = index + 1
    const matches = draw.filter((match) =>
      match.scheduled_season_week === slot.season_week
      && match.scheduled_day === day
      && match.match_status !== 'cancelled'
    )
    const rounds = Array.from(new Set(matches.map((match) => match.round_label).filter(Boolean)))
    const activity = rounds.length > 0
      ? rounds.join(' / ')
      : slot.phase === 'qualification'
        ? t('tournamentDoublesPage.activities.marketplaceQualifying')
        : t('tournamentDoublesPage.activities.matchRecovery')

    return {
      day,
      date: formatCompetitionWeekDay(slot.season_week, day),
      activity,
      kind: matches.length > 0 ? 'main' : 'preparation',
    }
  })
}

function formatMoment(moment: GameMoment | null | undefined, t: TFunction, localeTag: string, includeTime = true) {
  if (!moment) return t('tournamentDoublesPage.bracket.tbd')
  const date = new Intl.DateTimeFormat(localeTag, { month: 'long', day: 'numeric' }).format(new Date(2026, Math.max(0, moment.month - 1), moment.day))
  const seasonDate = t('notifications.context.seasonMoment', {
    season: moment.season,
    day: String(moment.day).padStart(2, '0'),
    month: String(moment.month).padStart(2, '0'),
    time: `${String(moment.hour).padStart(2, '0')}:${String(moment.minute).padStart(2, '0')}`,
    defaultValue: `Season ${moment.season} · ${date} · ${String(moment.hour).padStart(2, '0')}:${String(moment.minute).padStart(2, '0')}`,
  })
  if (!includeTime) return seasonDate.replace(/\s·\s\d{2}:\d{2}$/, '')
  return seasonDate
}

function playerName(first: string | null, last: string | null) {
  return `${first ?? ''} ${last ?? ''}`.trim() || 'TBD'
}

function teamName(
  first1: string | null,
  last1: string | null,
  first2: string | null,
  last2: string | null,
) {
  return `${playerName(first1, last1)} / ${playerName(first2, last2)}`
}

function doublesPhaseIndex(phase: DoublesTimeline['phase']) {
  const order: Record<DoublesTimeline['phase'], number> = {
    not_open: 0,
    marketplace_open: 1,
    partnership_resolution: 2,
    entry_locked: 3,
    draw_locked: 4,
  }
  return order[phase] ?? 0
}

function statusLabel(status: string, t: TFunction) {
  return t(`tournamentDoublesPage.statuses.${status}`, {
    defaultValue: status.replaceAll('_', ' ').replace(/\b\w/g, (letter) => letter.toUpperCase()),
  })
}

function singlesParticipationLabel(value: string, t: TFunction) {
  return t(`tournamentDoublesPage.participation.${value === 'main_draw' || value === 'qualification' || value === 'applied' ? value : 'none'}`)
}

function rankLabel(rank: number | null, points: number, t: TFunction, formatNumber: (value: number) => string) {
  return rank
    ? t('tournamentDoublesPage.rank.ranked', { rank: formatNumber(rank), points: formatNumber(points) })
    : t('tournamentDoublesPage.rank.unranked', { points: formatNumber(points) })
}


function isPlayerInDoublesMatch(match: DoublesDrawMatch, playerId: string | null | undefined) {
  if (!playerId) return false
  return [
    match.team1_player1_id,
    match.team1_player2_id,
    match.team2_player1_id,
    match.team2_player2_id,
  ].includes(playerId)
}

function doublesScheduleLabel(match: DoublesDrawMatch, t: TFunction) {
  if (match.scheduled_start_minute == null) {
    return match.match_status === 'bye'
      ? t('tournamentDoublesPage.scheduleStatus.bye')
      : t('tournamentDoublesPage.scheduleStatus.timeTbd')
  }
  const hour = String(Math.floor(match.scheduled_start_minute / 60)).padStart(2, '0')
  const minute = String(match.scheduled_start_minute % 60).padStart(2, '0')
  const court = match.court_number ? ` · ${t('tournamentDoublesPage.scheduleStatus.court', { court: match.court_number })}` : ''
  return t('tournamentDoublesPage.scheduleStatus.line', {
    week: match.scheduled_season_week,
    day: match.scheduled_day,
    time: `${hour}:${minute}`,
    court,
  })
}

interface DoublesBracketRound {
  label: string
  matches: number
  roundNumber: number
}

const DOUBLES_BRACKET_MATCH_WIDTH = 350
const DOUBLES_BRACKET_MATCH_HEIGHT = 76
const DOUBLES_BRACKET_COLUMN_GAP = 80
const DOUBLES_BRACKET_FIRST_ROUND_GAP = 14
const DOUBLES_BRACKET_STEP = DOUBLES_BRACKET_MATCH_HEIGHT + DOUBLES_BRACKET_FIRST_ROUND_GAP

function doublesBracketRounds(capacity: number, t: TFunction): DoublesBracketRound[] {
  const rounds: DoublesBracketRound[] = []
  let teams = capacity
  let roundNumber = 1
  while (teams >= 2) {
    const label = teams === 2
      ? t('tournamentDoublesPage.bracket.final')
      : teams === 4
        ? t('tournamentDoublesPage.bracket.semifinal')
        : teams === 8
          ? t('tournamentDoublesPage.bracket.quarterfinal')
          : t('tournamentDoublesPage.bracket.roundOf', { count: teams })
    rounds.push({ label, matches: teams / 2, roundNumber })
    teams /= 2
    roundNumber += 1
  }
  return rounds
}

function doublesBracketMatchCenter(roundIndex: number, matchIndex: number) {
  const firstRoundMatchSpan = 2 ** roundIndex
  const representedFirstMatchCenter = matchIndex * firstRoundMatchSpan + (firstRoundMatchSpan - 1) / 2
  return DOUBLES_BRACKET_MATCH_HEIGHT / 2 + representedFirstMatchCenter * DOUBLES_BRACKET_STEP
}

function doublesTeamLabel(match: DoublesDrawMatch | undefined, side: 1 | 2, t: TFunction) {
  if (!match) return t('tournamentDoublesPage.bracket.tbd')
  const teamId = side === 1 ? match.team1_id : match.team2_id
  if (!teamId) return match.schedule_reason === 'qualification_pending' && side === 2 ? t('tournamentDoublesPage.bracket.qualifier', {defaultValue:'Q · Qualifier'}) : match.match_status === 'bye' ? t('tournamentDoublesPage.bracket.bye') : t('tournamentDoublesPage.bracket.tbd')
  return side === 1
    ? teamName(match.team1_player1_first_name,match.team1_player1_last_name,match.team1_player2_first_name,match.team1_player2_last_name)
    : teamName(match.team2_player1_first_name,match.team2_player1_last_name,match.team2_player2_first_name,match.team2_player2_last_name)
}

function doublesBracketStatus(match: DoublesDrawMatch | undefined, side: 1 | 2, t: TFunction) {
  if (!match) return '—'
  const teamId = side === 1 ? match.team1_id : match.team2_id
  if (!teamId) return match.match_status === 'bye' ? t('tournamentDoublesPage.bracket.bye') : '—'
  if (match.winner_team_id === teamId) return t('tournamentDoublesPage.bracket.win')
  if (match.match_status === 'completed') return t('tournamentDoublesPage.bracket.out')
  if (match.match_status === 'in_progress') return t('tournamentDoublesPage.bracket.live')
  return match.match_status === 'bye' ? t('tournamentDoublesPage.bracket.bye') : '—'
}

export function DoublesPublishedDrawTree({ matches, teams, currentPlayerId, onOpenMatch, qualification = false }: { matches: DoublesDrawMatch[]; teams: TeamRow[]; currentPlayerId: string | null; onOpenMatch: (id: string) => void; qualification?: boolean }) {
  const { t } = useTranslation()
  const firstRound = matches.filter((match) => match.round_number === (qualification ? 101 : 1))
  const first = firstRound[0]
  const bracketSize = first?.bracket_size ?? 0
  const rounds: DoublesBracketRound[] = qualification ? (bracketSize ? [{label:t('tournamentDoublesPage.bracket.qualificationRound1',{defaultValue:'Qualification round 1'}),matches:bracketSize/2,roundNumber:101},{label:t('tournamentDoublesPage.bracket.finalQualification',{defaultValue:'Final qualification'}),matches:bracketSize/4,roundNumber:102}] : []) : doublesBracketRounds(bracketSize, t)
  const matchByRound = new Map(matches.map((match) => [`${match.round_number}:${match.match_number}`, match]))
  const teamById = new Map(teams.map((team) => [team.id, team]))

  if (rounds.length === 0) return null

  const width = rounds.length * DOUBLES_BRACKET_MATCH_WIDTH + (rounds.length - 1) * DOUBLES_BRACKET_COLUMN_GAP
  const height = Math.max(
    DOUBLES_BRACKET_MATCH_HEIGHT,
    (rounds[0].matches - 1) * DOUBLES_BRACKET_STEP + DOUBLES_BRACKET_MATCH_HEIGHT,
  )

  return (
    <section className="tlg-detail-panel tlg-doubles-bracket-panel">
      <header className="tlg-detail-panel-head tlg-doubles-bracket-head">
        <div>
          <span>{t('tournamentDoublesPage.bracket.official')}</span>
          <h2>{qualification ? t('tournamentDoublesPage.bracket.qualificationDraw',{defaultValue:'Qualification draw'}) : t('tournamentDoublesPage.bracket.tree')}</h2>
          <p>{qualification ? t('tournamentDoublesPage.bracket.qualificationSummary',{count:bracketSize/4,defaultValue:'{{count}} qualifying teams advance to the main draw'}) : t('tournamentDoublesPage.bracket.summary', { matches: firstRound.length, teams: bracketSize, week: first?.scheduled_season_week })}</p>
        </div>
        <span className="tlg-doubles-draw-published">{t('tournamentDoublesPage.bracket.drawPublished')}</span>
      </header>

      <div className="tlg-detail-bracket-scroll tlg-doubles-bracket-scroll">
        <div className="tlg-detail-bracket-headings" style={{ width }}>
          {rounds.map((round, roundIndex) => (
            <header
              key={`${round.label}-${round.matches}`}
              style={{ left: roundIndex * (DOUBLES_BRACKET_MATCH_WIDTH + DOUBLES_BRACKET_COLUMN_GAP), width: DOUBLES_BRACKET_MATCH_WIDTH }}
            >
              <strong>{round.label}</strong>
              <span>{t('tournamentDoublesPage.bracket.match', { count: round.matches })}</span>
            </header>
          ))}
        </div>

        <div className="tlg-detail-bracket-tree" style={{ width, height }}>
          <svg className="tlg-detail-bracket-connectors" width={width} height={height} viewBox={`0 0 ${width} ${height}`} aria-hidden="true">
            {rounds.slice(0, -1).flatMap((_, roundIndex) => {
              const parentRound = rounds[roundIndex + 1]
              const startX = roundIndex * (DOUBLES_BRACKET_MATCH_WIDTH + DOUBLES_BRACKET_COLUMN_GAP) + DOUBLES_BRACKET_MATCH_WIDTH
              const middleX = startX + DOUBLES_BRACKET_COLUMN_GAP / 2
              const endX = (roundIndex + 1) * (DOUBLES_BRACKET_MATCH_WIDTH + DOUBLES_BRACKET_COLUMN_GAP)

              return Array.from({ length: parentRound.matches }, (_, parentIndex) => {
                const firstY = doublesBracketMatchCenter(roundIndex, parentIndex * 2)
                const secondY = doublesBracketMatchCenter(roundIndex, parentIndex * 2 + 1)
                const parentY = doublesBracketMatchCenter(roundIndex + 1, parentIndex)

                return (
                  <path
                    key={`doubles-connector-${roundIndex}-${parentIndex}`}
                    d={`M ${startX} ${firstY} H ${middleX} M ${startX} ${secondY} H ${middleX} M ${middleX} ${firstY} V ${secondY} M ${middleX} ${parentY} H ${endX}`}
                  />
                )
              })
            })}
          </svg>

          {rounds.map((round, roundIndex) => (
            <section
              key={`${round.label}-${round.matches}`}
              className="tlg-detail-bracket-round"
              style={{ left: roundIndex * (DOUBLES_BRACKET_MATCH_WIDTH + DOUBLES_BRACKET_COLUMN_GAP), width: DOUBLES_BRACKET_MATCH_WIDTH }}
            >
              {Array.from({ length: round.matches }, (_, matchIndex) => {
                const top = doublesBracketMatchCenter(roundIndex, matchIndex) - DOUBLES_BRACKET_MATCH_HEIGHT / 2
                const match = matchByRound.get(`${round.roundNumber}:${matchIndex + 1}`)
                const ownMatch = Boolean(match && isPlayerInDoublesMatch(match, currentPlayerId))
                const scores = readCompletedDoublesScore(match)
                const clickable = Boolean(match?.team1_id && match?.team2_id)

                return (
                  <div
                    key={`${round.label}-${matchIndex}`}
                    className={`tlg-detail-bracket-match tlg-doubles-tree-match${ownMatch ? ' own-match' : ''}${scores ? ' scored' : ''}`}
                    style={{ top, width: DOUBLES_BRACKET_MATCH_WIDTH, height: DOUBLES_BRACKET_MATCH_HEIGHT }}
                  >
                    <DoublesBracketTeam
                      label={doublesTeamLabel(match, 1, t)}
                      team={match?.team1_id ? teamById.get(match.team1_id) : undefined}
                      status={doublesBracketStatus(match, 1, t)}
                      scores={scores?.map(s => s.score[0])}
                      winner={Boolean(match?.team1_id && match.winner_team_id === match.team1_id)}
                    />
                    <DoublesBracketTeam
                      label={doublesTeamLabel(match, 2, t)}
                      team={match?.team2_id ? teamById.get(match.team2_id) : undefined}
                      status={doublesBracketStatus(match, 2, t)}
                      scores={scores?.map(s => s.score[1])}
                      winner={Boolean(match?.team2_id && match.winner_team_id === match.team2_id)}
                    />
                    {clickable && match && <button type="button" className="tlg-doubles-tree-open" aria-label={`${t('tournamentDoublesPage.matchDetails.title', { defaultValue: 'Match overview' })}: ${doublesTeamLabel(match, 1, t)} / ${doublesTeamLabel(match, 2, t)}`} onClick={() => onOpenMatch(match.match_id)} />}
                  </div>
                )
              })}
            </section>
          ))}
        </div>
      </div>
    </section>
  )
}

function DoublesBracketTeam({ label, team, status, winner, scores }: { label: string; team?: TeamRow; status: string; winner: boolean; scores?: number[] }) {
  return (
    <div className={`tlg-doubles-tree-team${winner ? ' winner' : ''}`}>
      <span className="tlg-doubles-tree-flags" aria-hidden="true">
        {team ? (
          <>
            <CountryFlag countryCode={team.player1_country_code} width={15} height={10} />
            <CountryFlag countryCode={team.player2_country_code} width={15} height={10} />
          </>
        ) : null}
      </span>
      <span className="tlg-doubles-tree-team-name">{label}</span>
      <span className="tlg-doubles-tree-seed">{team?.seed_number ? `#${team.seed_number}` : ''}</span>
      {scores ? <span className="tlg-doubles-tree-scores">{[0, 1, 2].map(i => <span key={i}>{scores[i] ?? ''}</span>)}</span> : <span className={`tlg-doubles-tree-team-status status-${status.toLowerCase()}`}>{status}</span>}
    </div>
  )
}


type DoublesIdentity = { id: string | null; name: string; country?: string; image?: string | null }
type DoublesArchive = NonNullable<ReturnType<typeof readDoublesReplay>>

function doublesParticipants(match: DoublesDrawMatch): DoublesIdentity[] {
  return [
    {id:match.team1_player1_id,name:[match.team1_player1_first_name,match.team1_player1_last_name].filter(Boolean).join(' ')},
    {id:match.team1_player2_id,name:[match.team1_player2_first_name,match.team1_player2_last_name].filter(Boolean).join(' ')},
    {id:match.team2_player1_id,name:[match.team2_player1_first_name,match.team2_player1_last_name].filter(Boolean).join(' ')},
    {id:match.team2_player2_id,name:[match.team2_player2_first_name,match.team2_player2_last_name].filter(Boolean).join(' ')},
  ]
}

function DoublesPortrait({ identity, compact = false }: { identity: DoublesIdentity; compact?: boolean }) {
  const avatar = usePlayerAvatarUrl(identity.image)
  return <div className={`tlg-doubles-person${compact?' compact':''}`}>
    <div className="tlg-doubles-person-portrait">{avatar ? <img src={avatar} alt="" /> : <span aria-hidden="true">{identity.name.split(' ').map(n=>n[0]).slice(0,2).join(' ') || '—'}</span>}</div>
    <div className="tlg-doubles-person-name">{identity.country && <CountryFlag countryCode={identity.country} width={19} height={13} />}<strong>{identity.name || '—'}</strong></div>
  </div>
}

function DoublesStatistics({ match, replay }: { match: DoublesDrawMatch; replay: DoublesArchive }) {
  const { t } = useTranslation()
  const label = (id: string) => doublesParticipants(match).find(p=>p.id===id)?.name || '—'
  const fmt = (n: number, d: number) => d ? Math.round(100*n/d) + '%' : '—'
  const metrics = [
    ['Aces', 'aces'], ['Double faults', 'doubleFaults'], ['First serve in', 'firstServesIn', 'servicePoints'], ['First serve points won', 'firstServePointsWon', 'firstServesIn'], ['Second serve points won', 'secondServePointsWon', 'secondServePoints'], ['Receiving points won', 'returnPointsWon', 'returnPoints'], ['Winners', 'winners'], ['Forced errors', 'forcedErrors'], ['Unforced errors', 'unforcedErrors'], ['Break points converted', 'breakPointsConverted', 'breakPointsOpportunities'], ['Break points saved', 'breakPointsSaved', 'breakPointsFaced'], ['Net points won', 'netPointsWon', 'netPoints'], ['Service games held', 'serviceGamesHeld', 'serviceGames'],
  ]
  const metricValue = (stats: Record<string, number>, key: string, denominator?: string) => denominator ? fmt(stats[key], stats[denominator]) : stats[key]

  return <>
    <section className="tlg-match-stats-section tlg-doubles-overview-stats">
      <header><span>{t('tournamentPage.match.statistics')}</span><h3>{t('tournamentDoublesPage.matchDetails.teamStats', {defaultValue:'Team statistics'})}</h3></header>
      <div className="tlg-match-stats-table">
        <div className="tlg-doubles-stat-heading"><strong>{doublesTeamLabel(match,1,t)}</strong><span>{t('tournamentDoublesPage.matchDetails.statistic',{defaultValue:'Statistic'})}</span><strong>{doublesTeamLabel(match,2,t)}</strong></div>
        <div><strong>{replay.teamStats[0].pointsWon}</strong><span>{t('tournamentDoublesPage.matchDetails.totalPoints',{defaultValue:'Total points won'})}</span><strong>{replay.teamStats[1].pointsWon}</strong></div>
        {metrics.map(([name,key,denominator])=><div key={key}><strong>{metricValue(replay.teamStats[0],key,denominator)}</strong><span>{t('tournamentDoublesPage.matchDetails.metric.'+key,{defaultValue:name})}</span><strong>{metricValue(replay.teamStats[1],key,denominator)}</strong></div>)}
      </div>
    </section>
    <section className="tlg-match-stats-section tlg-doubles-overview-stats">
      <header><span>{t('tournamentPage.match.statistics')}</span><h3>{t('tournamentDoublesPage.matchDetails.playerStats',{defaultValue:'Individual player statistics'})}</h3></header>
      <div className="tlg-doubles-stat-scroll tlg-doubles-individual-stats"><table className="tlg-doubles-details-score"><thead><tr><th scope="col" colSpan={2}>{doublesTeamLabel(match,1,t)}</th><th scope="col">{t('tournamentDoublesPage.matchDetails.statistic',{defaultValue:'Statistic'})}</th><th scope="col" colSpan={2}>{doublesTeamLabel(match,2,t)}</th></tr><tr>{replay.stats.slice(0,2).map(s=><th key={s.playerId}>{label(s.playerId)}</th>)}<th scope="col">—</th>{replay.stats.slice(2,4).map(s=><th key={s.playerId}>{label(s.playerId)}</th>)}</tr></thead><tbody>
      {metrics.map(([name,key,denominator])=><tr key={key}>{replay.stats.slice(0,2).map(s=><td key={s.playerId}>{metricValue(s,key,denominator)}</td>)}<th scope="row">{t('tournamentDoublesPage.matchDetails.metric.'+key,{defaultValue:name})}</th>{replay.stats.slice(2,4).map(s=><td key={s.playerId}>{metricValue(s,key,denominator)}</td>)}</tr>)}
      </tbody></table></div>
    </section>
  </>
}

function DoublesHistoricalReplay({ match, replay, identities, onClose, contextLabel }: { match: DoublesDrawMatch; replay: DoublesArchive; identities: DoublesIdentity[]; onClose: () => void; contextLabel?: string }) {
  const { t } = useTranslation()
  const [watching,setWatching]=useState(false)
  const [position,setPosition]=useState(0)
  const [playing,setPlaying]=useState(false)
  const [speed,setSpeed]=useState(1)
  const length=replay.frames.length
  useEffect(()=>{
    if(!playing||position>=length)return
    const timer=window.setTimeout(()=>setPosition(p=>Math.min(p+1,length)),1000/speed)
    return()=>window.clearTimeout(timer)
  },[playing,position,length,speed])
  useEffect(()=>{if(position>=length)setPlaying(false)},[position,length])
  const label=(id:string)=>identities.find(p=>p.id===id)?.name || '—'
  const frame=replay.frames[position-1]
  const point=replay.events[position-1]
  const outcomeLabels:Record<string,string>={ace:'Ace',doubleFault:'Double fault',winner:'Winner',forcedError:'Forced error',unforcedError:'Unforced error'}
  const pointScore=(side:number)=>{
    if(!frame)return '0'
    if(frame.phase!=='game')return frame.points[side]
    const [a,b]=frame.points
    if(a>=3&&b>=3)return a===b?'40':frame.points[side]>frame.points[1-side]?'AD':'40'
    return ['0','15','30','40'][frame.points[side]]??'40'
  }
  const activeSet=frame?.completedSets??0
  const gridTemplateColumns='minmax(260px,1fr) repeat(3, minmax(52px,78px)) minmax(65px,90px) minmax(65px,90px)'
  const describe=(e:DoublesArchive['events'][number])=>label(e.actorId)+' · '+t('tournamentDoublesPage.matchDetails.outcome.'+e.outcome,{defaultValue:outcomeLabels[e.outcome]})
  return <Dialog.Root open onOpenChange={open=>{if(!open)onClose()}}>
    <Dialog.Portal>
      <Dialog.Overlay className="tlg-doubles-replay-overlay" />
      <Dialog.Content className="tlg-replay-modal tlg-doubles-replay-dialog" onCloseAutoFocus={event=>{event.preventDefault();document.querySelector<HTMLButtonElement>('.tlg-doubles-overview-dialog .tlg-match-replay-open')?.focus()}}>
        <Dialog.Close asChild><button type="button" className="tlg-replay-close" aria-label={t('tournamentDoublesPage.matchDetails.close',{defaultValue:'Close'})}>×</button></Dialog.Close>
        <header className="tlg-replay-head"><div><span>{t('tournamentDoublesPage.matchDetails.historical',{defaultValue:'Historical replay · pre-calculated match'})}</span><Dialog.Title>{t('tournamentDoublesPage.matchDetails.replay',{defaultValue:'Match replay'})}</Dialog.Title><Dialog.Description>{contextLabel??match.round_label} · {doublesScheduleLabel(match,t)}</Dialog.Description></div><strong>{position===length?t('tournamentPage.match.finalResult',{defaultValue:'Final result'}):t('tournamentDoublesPage.matchDetails.replay',{defaultValue:'Replay'})}</strong></header>
        {!watching ? <div className="tlg-replay-completed-wrap">
          <div className="tlg-replay-finished tlg-replay-result-layout tlg-doubles-replay-result-layout">
            {([1,2] as const).map(side=><article key={side} className={`tlg-replay-player-card tlg-doubles-replay-result-card side-${side}${match.winner_team_id&&match.winner_team_id===(side===1?match.team1_id:match.team2_id)?' winner':''}`}>
              {match.winner_team_id&&match.winner_team_id===(side===1?match.team1_id:match.team2_id)&&<span className="tlg-replay-winner-badge">{t('tournamentDoublesPage.matchDetails.winner',{defaultValue:'Winner'})}</span>}
              <div className="tlg-doubles-replay-final-portraits">{identities.slice((side-1)*2,side*2).map((identity,i)=><DoublesPortrait key={identity.id??i} identity={identity}/>)}</div>
            </article>)}
            <div className="tlg-replay-result-center"><span>{t('tournamentPage.match.finalResult',{defaultValue:'Official result'})}</span><h3>{replay.scores.map(s=>s.score.join('–')).join(', ')}</h3>
              {match.winner_team_id&&<p><strong>{doublesTeamLabel(match,match.winner_team_id===match.team1_id?1:2,t)}</strong> {t('tournamentDoublesPage.matchDetails.wonMatch',{defaultValue:'won the match.'})}</p>}
              <button type="button" className="tlg-replay-watch-button" onClick={()=>{setPosition(0);setWatching(true);setPlaying(true)}}><span aria-hidden="true">▶</span> {t('tournamentDoublesPage.matchDetails.watchReplay',{defaultValue:'Watch Replay'})}</button>
              <small>{t('tournamentDoublesPage.matchDetails.historical',{defaultValue:'Historical replay · pre-calculated match'})}</small>
            </div>
          </div>
          <div className="tlg-replay-match-meta tlg-doubles-replay-meta">
            <div className="tlg-replay-meta-item"><span>{t('tournamentDoublesPage.matchDetails.schedule',{defaultValue:'Schedule'})}</span><strong>{doublesScheduleLabel(match,t)}</strong></div>
            <div className="tlg-replay-meta-item"><span>{t('tournamentDoublesPage.matchDetails.tournament',{defaultValue:'Tournament'})}</span><strong>{contextLabel??'—'}</strong></div>
            <div className="tlg-replay-meta-item"><span>{t('tournamentDoublesPage.matchDetails.court',{defaultValue:'Court'})}</span><strong>{match.court_number??'—'}</strong></div>
            <div className="tlg-replay-meta-item"><span>{t('tournamentDoublesPage.matchDetails.round',{defaultValue:'Round'})}</span><strong>{match.round_label}</strong><small>#{match.match_number}</small></div>
            <div className="tlg-replay-meta-item"><span>{t('tournamentDoublesPage.matchDetails.startTime',{defaultValue:'Start time'})}</span><strong>{match.scheduled_start_minute==null?'—':String(Math.floor(match.scheduled_start_minute/60)).padStart(2,'0')+':'+String(match.scheduled_start_minute%60).padStart(2,'0')}</strong></div>
          </div>
        </div> : <>
        <div className="tlg-replay-score-table-wrap"><div className="tlg-replay-score-table">
          <div className="tlg-replay-score-header" style={{gridTemplateColumns}}><span>{t('tournamentDoublesPage.matchDetails.team',{defaultValue:'Team'})}</span>{[0,1,2].map(i=><span key={i}>{i===2&&frame?.phase==='matchTiebreak'?'MTB':t('tournamentPage.match.set',{number:i+1,defaultValue:'Set '+(i+1)})}</span>)}<span>{t('tournamentDoublesPage.matchDetails.games',{defaultValue:'Games'})}</span><span>{t('tournamentDoublesPage.matchDetails.points',{defaultValue:'Points'})}</span></div>
          {([0,1] as const).map(side=><div className="tlg-replay-score-row" key={side} style={{gridTemplateColumns}}>
            <div className="tlg-doubles-replay-team">{identities.slice(side*2,side*2+2).map((identity,i)=><DoublesPortrait key={identity.id??i} identity={identity} compact />)}</div>
            {[0,1,2].map(i=><strong key={i} className={`set-cell${i===activeSet&&position<length?' active':''}`}>{i<activeSet?replay.scores[i]?.score[side]??'—':i===activeSet&&position<length?(frame?.phase==='matchTiebreak'?pointScore(side):frame?.games[side]??0):'—'}</strong>)}
            <strong className="set-cell">{frame?.games[side]??0}</strong><strong className="point-cell">{pointScore(side)}</strong>
          </div>)}
        </div></div>
        <div className="tlg-replay-progress-wrap"><input className="tlg-doubles-replay-range" type="range" min={0} max={length} value={position} aria-label={t('tournamentDoublesPage.matchDetails.position',{defaultValue:'Replay position'})} onChange={e=>{setPlaying(false);setPosition(Number(e.target.value))}}/><div><span>{position} / {length} {t('tournamentDoublesPage.matchDetails.points',{defaultValue:'Points'})}</span><span>{Math.round(position/Math.max(1,length)*100)}%</span></div></div>
        <div className="tlg-replay-controls tlg-doubles-replay-controls"><button type="button" onClick={()=>{setPlaying(false);setPosition(0)}}>{t('tournamentDoublesPage.matchDetails.restart',{defaultValue:'Restart'})}</button><button type="button" className="active" disabled={position>=length&&!playing} onClick={()=>setPlaying(v=>!v)}>{playing?t('tournamentDoublesPage.matchDetails.pause',{defaultValue:'Pause'}):t('tournamentDoublesPage.matchDetails.play',{defaultValue:'Play'})}</button><button type="button" disabled={position>=length} onClick={()=>{setPlaying(false);setPosition(p=>Math.min(p+1,length))}}>{t('tournamentDoublesPage.matchDetails.nextPoint',{defaultValue:'Next point'})}</button><select value={speed} aria-label={t('tournamentDoublesPage.matchDetails.speed',{defaultValue:'Playback speed'})} onChange={e=>setSpeed(Number(e.target.value))}>{[.5,1,2,4].map(s=><option key={s} value={s}>{s}×</option>)}</select></div>
        <div className="tlg-replay-feed"><header><span>Point-by-point</span><strong aria-live="polite">{point?describe(point):t('tournamentDoublesPage.matchDetails.ready',{defaultValue:'Ready to play'})}</strong></header>
          {replay.events.slice(Math.max(0,position-8),position).map((e,i)=><div key={Math.max(0,position-8)+i}><span>#{Math.max(0,position-8)+i+1}</span><strong>{describe(e)}</strong><small>{doublesTeamLabel(match,(e.winnerTeam+1) as 1|2,t)}</small></div>).reverse()}
        </div>
        </>}
      </Dialog.Content>
    </Dialog.Portal>
  </Dialog.Root>
}


function DoublesTournamentHistory({match,draw}:{match:DoublesDrawMatch;draw:DoublesDrawMatch[]}) {
  const {t}=useTranslation()
  const [meetings,setMeetings]=useState<{status:'loading'|'ready'|'unavailable';rows:{id:string;winner_team_id:string|null;team1_id:string;team2_id:string}[]}>({status:'loading',rows:[]})
  const participants=doublesParticipants(match)
  const ids=participants.map(p=>p.id??'').join(',')
  useEffect(()=>{
    let active=true
    setMeetings({status:'loading',rows:[]})
    const [a,b,c,d]=ids.split(',')
    if(!a||!b||!c||!d){setMeetings({status:'unavailable',rows:[]});return}
    const lookup=async(x:string,y:string)=>supabase.from('tournament_doubles_teams').select('id').or(`and(player1_id.eq.${x},player2_id.eq.${y}),and(player1_id.eq.${y},player2_id.eq.${x})`)
    void (async()=>{
      try{
        const [left,right]=await Promise.all([lookup(a,b),lookup(c,d)])
        if(left.error||right.error)throw Error('Team history unavailable')
        const l=(left.data??[]).map(x=>x.id),r=(right.data??[]).map(x=>x.id)
        if(!l.length||!r.length){if(active)setMeetings({status:'ready',rows:[]});return}
        const result=await supabase.from('tournament_doubles_matches').select('id,winner_team_id,team1_id,team2_id').eq('status','completed').neq('id',match.match_id).or(`and(team1_id.in.(${l.join(',')}),team2_id.in.(${r.join(',')})),and(team1_id.in.(${r.join(',')}),team2_id.in.(${l.join(',')}))`).order('completed_at',{ascending:false}).limit(20)
        if(result.error)throw Error('History unavailable')
        if(active)setMeetings({status:'ready',rows:(result.data??[]).map(x=>({id:x.id,winner_team_id:x.winner_team_id,team1_id:l.includes(x.team1_id)?'left':'right',team2_id:l.includes(x.team2_id)?'left':'right'})).map((x,i)=>({...x,winner_team_id:result.data?.[i]?.winner_team_id&&l.includes(result.data[i].winner_team_id)?'left':result.data?.[i]?.winner_team_id&&r.includes(result.data[i].winner_team_id)?'right':null}))})
      }catch{if(active)setMeetings({status:'unavailable',rows:[]})}
    })()
    return()=>{active=false}
  },[ids,match.match_id])
  const roundOrder=(n:number)=>n>=101?n-103:n
  const rounds=Array.from(new Set(draw.filter(m=>roundOrder(m.round_number)<roundOrder(match.round_number)&&m.match_status==='completed'&&[match.team1_id,match.team2_id].some(id=>id&&(m.team1_id===id||m.team2_id===id))).map(m=>m.round_number))).sort((a,b)=>roundOrder(a)-roundOrder(b))
  const rowFor=(teamId:string|null,round:number)=>draw.find(m=>teamId&&m.round_number===round&&m.match_status==='completed'&&(m.team1_id===teamId||m.team2_id===teamId))
  const resultFor=(m:DoublesDrawMatch|undefined,teamId:string|null)=>{
    if(!m)return '—'
    const side=m.team1_id===teamId?1:2
    const scores=readCompletedDoublesScore(m)
    if(!scores)return doublesBracketStatus(m,side,t)
    let won=0,lost=0
    for(const s of scores){if(s.score[side-1]>s.score[2-side])won++;else lost++}
    return won+'–'+lost
  }
  return <section className="tlg-prematch-insights tlg-doubles-history">
    <div className="tlg-prematch-panel"><header><div><span>{t('tournamentPage.match.thisTournament',{defaultValue:'This tournament'})}</span><h3>{t('tournamentPage.match.roadToMatch',{defaultValue:'Road to this match'})}</h3></div></header>
      {rounds.length?<div className="tlg-doubles-road-table">{rounds.map(round=>{
        const l=rowFor(match.team1_id,round),r=rowFor(match.team2_id,round)
        return <div key={round}><span>{l?doublesTeamLabel(l,l.team1_id===match.team1_id?2:1,t):'—'}</span><b>{resultFor(l,match.team1_id)}</b><small>{(l??r)?.round_label}</small><b>{resultFor(r,match.team2_id)}</b><span>{r?doublesTeamLabel(r,r.team1_id===match.team2_id?2:1,t):'—'}</span></div>
      })}</div>:<div className="tlg-match-empty">{t('tournamentDoublesPage.matchDetails.noEarlierRounds',{defaultValue:'No previous completed rounds available.'})}</div>}
    </div>
    <div className="tlg-prematch-panel"><header><div><span>{t('tournamentPage.match.headToHead',{defaultValue:'Head to head'})}</span><h3>{t('tournamentPage.match.meetings',{defaultValue:'Previous meetings'})}</h3></div></header>
      {meetings.status==='loading'?<div className="tlg-match-empty">{t('tournamentPage.match.loading',{defaultValue:'Loading…'})}</div>:meetings.status==='unavailable'?<div className="tlg-match-empty">{t('tournamentDoublesPage.matchDetails.historyUnavailable',{defaultValue:'Team history unavailable.'})}</div>:meetings.rows.length?<div className="tlg-doubles-h2h"><strong>{doublesTeamLabel(match,1,t)}</strong><b>{meetings.rows.filter(m=>m.winner_team_id==='left').length} – {meetings.rows.filter(m=>m.winner_team_id==='right').length}</b><strong>{doublesTeamLabel(match,2,t)}</strong><small>{t('tournamentDoublesPage.matchDetails.recentMeetings',{defaultValue:'Most recent completed meetings (up to 20)'})}</small></div>:<div className="tlg-match-empty">{t('tournamentDoublesPage.matchDetails.noMeetings',{defaultValue:'No previous meetings'})}</div>}
    </div>
  </section>
}

export function DoublesMatchDetails({ match, onClose, contextLabel, draw = [] }: { match: DoublesDrawMatch | undefined; onClose: () => void; contextLabel?: string; draw?: DoublesDrawMatch[] }) {
  const { t } = useTranslation()
  const [archive, setArchive] = useState<{id:string;data:unknown} | null>(null)
  const [pendingId, setPendingId] = useState<string | null>(null)
  const matchId = match?.match_id
  const terminal = match?.match_status === 'completed'
  useEffect(() => {
    setArchive(null)
    setPendingId(null)
    if (!matchId || !terminal) return
    let cancelled = false
    setPendingId(matchId)
    void supabase.rpc('get_completed_doubles_replay_v1', { p_match_id: matchId }).then(({data,error}) => {
      if (!cancelled) { setArchive({id:matchId,data:error?null:data});setPendingId(null) }
    }, () => { if (!cancelled) {setArchive({id:matchId,data:null});setPendingId(null)} })
    return () => { cancelled = true }
  }, [matchId, terminal])
  const replay = useMemo(() => archive && archive.id === matchId ? readDoublesReplay(match,archive.data) : null,[archive,match,matchId])
  const scores = readCompletedDoublesScore(match) ?? replay?.scores
  const [replayOpenId,setReplayOpenId]=useState<string|null>(null)
  const [profiles,setProfiles]=useState<Record<string,{image_path?:string|null;country_code?:string}>>({})
  const ids=match?doublesParticipants(match).map(p=>p.id).filter((id):id is string=>Boolean(id)).join(','):''
  useEffect(()=>{
    let active=true
    setProfiles({})
    if(!ids)return
    void Promise.all(ids.split(',').map(async id=>{
      try{
        const {data,error}=await supabase.rpc('get_player_profile_v2',{p_player_id:id})
        const row=Array.isArray(data)?data[0]:data
        return [id,!error&&row?{image_path:row.image_path,country_code:row.country_code}:{}] as const
      }catch{return [id,{}] as const}
    })).then(rows=>{if(active)setProfiles(Object.fromEntries(rows))})
    return()=>{active=false}
  },[ids])
  useEffect(()=>{setReplayOpenId(null)},[matchId])
  const identities=match?doublesParticipants(match).map(p=>({...p,image:p.id?profiles[p.id]?.image_path:null,country:p.id?profiles[p.id]?.country_code:undefined})):[]
  const title=t('tournamentDoublesPage.matchDetails.title',{defaultValue:'Match overview'})
  return (
    <Dialog.Root open={Boolean(match)} onOpenChange={open=>{if(!open)onClose()}}>
      <Dialog.Portal>
        <Dialog.Overlay className="tlg-match-modal-backdrop tlg-doubles-overview-overlay" />
        <Dialog.Content className="tlg-match-modal tlg-doubles-overview-dialog">
          <Dialog.Close asChild><button type="button" className="tlg-match-modal-close" aria-label={t('tournamentDoublesPage.matchDetails.close',{defaultValue:'Close'})}>×</button></Dialog.Close>
          {match&&<>
            <header className="tlg-match-modal-head"><div><span>{contextLabel??title} · {t('tournamentDoublesPage.matchDetails.team',{defaultValue:'Doubles'})}</span><Dialog.Title>{match.round_label} · {t('tournamentPage.match.dialogAria',{defaultValue:'Match'})} {match.match_number}</Dialog.Title><Dialog.Description>{doublesScheduleLabel(match,t)}</Dialog.Description></div>
              <div className="tlg-match-result-actions"><strong className={`match-status status-${match.match_status}`}>{match.match_status.replaceAll('_',' ')}</strong>{replay&&<button type="button" className="tlg-match-replay-open" onClick={()=>setReplayOpenId(match.match_id)}>▶ {t('tournamentDoublesPage.matchDetails.replay',{defaultValue:'Watch replay'})}</button>}</div>
            </header>
            <div className="tlg-match-versus tlg-doubles-overview-versus">
              {([1,2] as const).map(side=><div key={side} className={`tlg-doubles-overview-team side-${side}${match.winner_team_id&&match.winner_team_id===(side===1?match.team1_id:match.team2_id)?' winner':''}`}>
                <div className="tlg-doubles-team-heading"><strong>{doublesTeamLabel(match,side,t)}</strong><span>{doublesBracketStatus(match,side,t)}</span></div>
                <div className="tlg-doubles-team-portraits">{identities.slice((side-1)*2,side*2).map((identity,i)=><DoublesPortrait key={identity.id??i} identity={identity}/>)}</div>
              </div>)}
              <div className="tlg-match-versus-center"><strong>VS</strong><span>{terminal?t('tournamentPage.match.finalResult'):t('tournamentPage.match.upcoming')}</span></div>
            </div>
            <DoublesTournamentHistory match={match} draw={draw}/>
            {terminal&&<section className="tlg-match-score-section"><header><span>{t('tournamentPage.match.score')}</span><h3>{t('tournamentPage.match.setBySet')}</h3></header>
              {scores?<div className="tlg-doubles-stat-scroll tlg-doubles-overview-score"><table className="tlg-doubles-details-score"><thead><tr><th scope="col">{t('tournamentDoublesPage.matchDetails.team',{defaultValue:'Team'})}</th>{scores.map((s,i)=><th key={i} scope="col">{s.type==='matchTiebreak'?'MTB':t('tournamentPage.match.set',{number:i+1})}</th>)}<th scope="col">{t('tournamentDoublesPage.matchDetails.result',{defaultValue:'Result'})}</th></tr></thead><tbody>{([1,2] as const).map(side=><tr key={side} className={match.winner_team_id&&match.winner_team_id===(side===1?match.team1_id:match.team2_id)?'winner':''}><th scope="row">{doublesTeamLabel(match,side,t)}</th>{scores.map((s,i)=><td key={i}>{s.score[side-1]}{s.tiebreak&&<sup>{s.tiebreak[side-1]}</sup>}</td>)}<td>{doublesBracketStatus(match,side,t)}</td></tr>)}</tbody></table></div>:<div className="tlg-match-empty">{t('tournamentDoublesPage.matchDetails.noScore',{defaultValue:'No verified set score is available for this match.'})}</div>}
            </section>}
            {replay?<DoublesStatistics match={match} replay={replay}/>:terminal&&<div className="tlg-match-stats-section"><div className="tlg-match-empty">{pendingId===matchId?t('tournamentDoublesPage.matchDetails.loadingReplay',{defaultValue:'Loading match archive…'}):t('tournamentDoublesPage.matchDetails.noReplay',{defaultValue:'No verified historical replay is available.'})}</div></div>}
            {replay&&replayOpenId===match.match_id&&<DoublesHistoricalReplay key={match.match_id} match={match} replay={replay} identities={identities} contextLabel={contextLabel} onClose={()=>setReplayOpenId(null)}/>}
          </>}
        </Dialog.Content>
      </Dialog.Portal>
    </Dialog.Root>
  )
}

export default function TournamentDoublesPage() {
  const { t } = useTranslation()
  const { formatCurrency, formatNumber, localeTag } = useLocalization()
  const { competitionId } = useParams()
  const { player } = useAuth()
  const [hub, setHub] = useState<DoublesHub | null>(null)
  const [detail, setDetail] = useState<TournamentDetailRow | null>(null)
  const [draw, setDraw] = useState<DoublesDrawMatch[]>([])
  const [searchParams, setSearchParams] = useSearchParams()
  const matchFromUrl = searchParams.get('match')
  const [selectedMatchId, setSelectedMatchId] = useState<string | null>(matchFromUrl)
  const selectedMatch = draw.find(match => match.match_id === selectedMatchId)
  useEffect(() => { setSelectedMatchId(matchFromUrl) }, [competitionId, matchFromUrl])
  const closeSelectedMatch = () => {
    setSelectedMatchId(null)
    if (matchFromUrl) setSearchParams(prev => {
      const next = new URLSearchParams(prev)
      next.delete('match')
      return next
    }, { replace: true })
  }
  const [loading, setLoading] = useState(true)
  const [busyKey, setBusyKey] = useState<string | null>(null)
  const [error, setError] = useState<string | null>(null)

  const load = useCallback(async () => {
    if (!competitionId) return

    const [hubResponse, drawResponse, detailResponse, scoresResponse] = await Promise.all([
      supabase.rpc('get_tournament_doubles_hub_v1', { p_competition_id: competitionId }),
      supabase.rpc('get_tournament_doubles_draw_v1', { p_competition_id: competitionId }),
      supabase.rpc('get_tournament_detail_v1', { p_competition_id: competitionId }),
      supabase.rpc('get_completed_doubles_scores_v1', { p_competition_id: competitionId }),
    ])

    if (hubResponse.error) {
      setError(hubResponse.error.message)
      setHub(null)
      setDetail(null)
      setDraw([])
    } else {
      setError(null)
      setHub(hubResponse.data as DoublesHub)
      const scoreMap = !scoresResponse.error && scoresResponse.data && typeof scoresResponse.data === 'object' && !Array.isArray(scoresResponse.data) ? scoresResponse.data as Record<string, unknown> : {}
      setDraw(drawResponse.error ? [] : ((drawResponse.data ?? []) as DoublesDrawMatch[]).map(match => ({ ...match, set_scores: match.match_status === 'completed' ? (Object.prototype.hasOwnProperty.call(scoreMap, match.match_id) ? scoreMap[match.match_id] : match.set_scores) : undefined })))
      const detailRow = Array.isArray(detailResponse.data) ? detailResponse.data[0] : detailResponse.data
      setDetail(detailResponse.error || !detailRow ? null : (detailRow as TournamentDetailRow))
    }

    setLoading(false)
  }, [competitionId])

  useEffect(() => {
    void load()
    if (!competitionId) return

    const channel = supabase
      .channel(`doubles-hub-${competitionId}`)
      .on('postgres_changes', { event: '*', schema: 'public', table: 'tournament_doubles_partner_listings', filter: `competition_id=eq.${competitionId}` }, () => void load())
      .on('postgres_changes', { event: '*', schema: 'public', table: 'tournament_doubles_partner_invitations', filter: `competition_id=eq.${competitionId}` }, () => void load())
      .on('postgres_changes', { event: '*', schema: 'public', table: 'tournament_doubles_teams', filter: `competition_id=eq.${competitionId}` }, () => void load())
      .on('postgres_changes', { event: '*', schema: 'public', table: 'tournament_doubles_matches', filter: `competition_id=eq.${competitionId}` }, () => void load())
      .subscribe()

    return () => {
      void supabase.removeChannel(channel)
    }
  }, [competitionId, load])

  const outgoingByPartner = useMemo(() => new Map(
    (hub?.outgoing_invitations ?? []).map((invitation) => [invitation.partner_id, invitation]),
  ), [hub?.outgoing_invitations])

  async function runAction(key: string, action: () => Promise<{ error: { message: string } | null }>) {
    setBusyKey(key)
    setError(null)
    const result = await action()
    if (result.error) setError(result.error.message)
    await load()
    setBusyKey(null)
  }

  async function setLooking(looking: boolean) {
    if (!competitionId) return
    await runAction(looking ? 'listing-on' : 'listing-off', async () => {
      const { error: actionError } = await supabase.rpc('set_doubles_partner_listing_v1', {
        p_competition_id: competitionId,
        p_looking: looking,
      })
      return { error: actionError }
    })
  }

  async function invite(playerId: string) {
    if (!competitionId) return
    await runAction(`invite-${playerId}`, async () => {
      const { error: actionError } = await supabase.rpc('send_doubles_partner_invitation_v1', {
        p_competition_id: competitionId,
        p_invitee_player_id: playerId,
      })
      return { error: actionError }
    })
  }

  async function respond(invitationId: string, accept: boolean) {
    await runAction(`${accept ? 'accept' : 'decline'}-${invitationId}`, async () => {
      const { error: actionError } = await supabase.rpc('respond_doubles_partner_invitation_v1', {
        p_invitation_id: invitationId,
        p_accept: accept,
      })
      return { error: actionError }
    })
  }

  async function cancelInvitation(invitationId: string) {
    await runAction(`cancel-${invitationId}`, async () => {
      const { error: actionError } = await supabase.rpc('cancel_doubles_partner_invitation_v1', {
        p_invitation_id: invitationId,
      })
      return { error: actionError }
    })
  }

  async function withdrawTeam() {
    if (!competitionId) return
    await runAction('withdraw-team', async () => {
      const { error: actionError } = await supabase.rpc('withdraw_from_doubles_v1', {
        p_competition_id: competitionId,
      })
      return { error: actionError }
    })
  }

  if (loading) {
    return (
      <GameLayout title={t('tournamentDoublesPage.title')} subtitle={t('tournamentDoublesPage.loadingSubtitle')}>
        <div className="tlg-detail-loading">{t('tournamentDoublesPage.loading')}</div>
      </GameLayout>
    )
  }

  if (!hub?.core?.enabled || !hub.tournament) {
    return (
      <GameLayout title={t('tournamentDoublesPage.title')} subtitle={t('tournamentDoublesPage.subtitle')}>
        <div className="tlg-detail-error">
          <strong>{t('tournamentDoublesPage.unavailableTitle')}</strong>
          <p>{error ?? t('tournamentDoublesPage.unavailableBody')}</p>
          <Link to={competitionId ? `/game/tournaments/${competitionId}` : '/game/calendar?tab=tournament-calendar'}>{t('tournamentDoublesPage.backTournament')}</Link>
        </div>
      </GameLayout>
    )
  }

  const { tournament, core, timeline } = hub
  const listingActive = hub.my_listing?.status === 'active'
  const hasLiveTeam = hub.my_team && ['confirmed', 'active', 'alternate'].includes(hub.my_team.status)
  const canList = timeline.can_create_listing && hub.availability.available && !hasLiveTeam
  const canInvite = timeline.can_send_invitation && hub.availability.available && !hasLiveTeam
  const surface = detail?.surface ?? (
    ['hard', 'clay', 'grass'].includes(tournament.surface.toLowerCase())
      ? tournament.surface.toLowerCase() as 'hard' | 'clay' | 'grass'
      : 'hard'
  )
  const environment = detail?.environment ?? 'outdoor'
  const countryName = detail?.country_name ?? tournament.country_code
  const categoryLabel = detail?.category_label ?? tournament.category_code.replaceAll('_', ' ')
  const seasonNumber = detail?.season_number ?? timeline.tournament_start.season
  const entryPhaseIndex = doublesPhaseIndex(timeline.phase)
  const ownDrawMatches = draw
    .filter((match) => isPlayerInDoublesMatch(match, player?.id) && match.match_status !== 'bye' && match.match_status !== 'cancelled')
    .sort((left, right) => right.round_number - left.round_number || right.match_number - left.match_number)
  const activeOwnDrawMatch = ownDrawMatches.find((match) => ['scheduled','in_progress'].includes(match.match_status)) ?? ownDrawMatches[0] ?? null

  return (
    <GameLayout title={`${tournament.name} Doubles`} subtitle={`${tournament.world} · ${tournament.city} · ${tournament.surface} doubles`}>
      <div className="tlg-detail-page tlg-doubles-page">
        <Link to="/game/calendar?tab=tournament-calendar" className="tlg-detail-back-link">
          <ArrowLeft size={15} /> {t('tournamentDoublesPage.backCalendar')}
        </Link>

        <nav className="tlg-tournament-discipline-tabs tlg-standard-tabs" aria-label={t('tournamentDoublesPage.competitionAria')}>
          <Link to={`/game/tournaments/${competitionId}`}>{t('tournamentDoublesPage.singles')}</Link>
          <Link to={`/game/tournaments/${competitionId}/doubles`} className="active" aria-current="page">{t('tournamentDoublesPage.doubles')}</Link>
        </nav>

        <section className="tlg-detail-hero">
          <div className="tlg-detail-surface-card">
            <img
              src={SURFACE_IMAGES[surface]}
              alt={t('tournamentDoublesPage.surfaceAlt', { surface: titleCase(surface) })}
              className="tlg-detail-surface-image"
            />
            <div className="tlg-detail-surface-copy">
              <strong>{titleCase(surface)}</strong>
              <span>{t('tournamentDoublesPage.court', { environment: titleCase(environment) })}</span>
            </div>
          </div>

          <div className="tlg-detail-hero-copy">
            <div className="tlg-detail-eyebrow">{t('tournamentDoublesPage.seasonEyebrow', { season: seasonNumber, world: tournament.world })}</div>
            <h1>{tournament.name}</h1>

            <div className="tlg-detail-location-line">
              <CountryFlag
                countryCode={tournament.country_code}
                countryName={countryName}
                width={24}
                height={16}
              />
              <div>
                <strong>{tournament.city}, {countryName}</strong>
                <span><MapPin size={13} /> {t('tournamentDoublesPage.officialLocation')}</span>
              </div>
            </div>

            <p>
              {t('tournamentDoublesPage.description', { category: categoryLabel, surface: titleCase(surface), city: tournament.city })}
            </p>

            <div className="tlg-detail-tags">
              <span>{categoryLabel}</span>
              <span>{titleCase(surface)}</span>
              <span>{titleCase(environment)}</span>
              <span>{t('tournamentDoublesPage.doubles')}</span>
            </div>
          </div>

          <div className={'tlg-detail-logo-slot' + (detail?.logo_url ? ' tlg-detail-logo-slot-recovered' : '')} aria-label={t('tournamentDoublesPage.logoAria')}>
            {detail?.logo_url ? (
              <img
                className="tlg-tournament-logo-image tlg-tournament-logo-image-ready"
                src={detail.logo_url}
                alt={t('tournamentDoublesPage.logoAlt', { name: tournament.name })}
                decoding="async"
              />
            ) : (
              <>
                <span>{tournamentInitials(tournament.name)}</span>
                <small>{tournament.name}</small>
              </>
            )}
          </div>
        </section>

        <section className="tlg-detail-stats-grid">
          <article><span>{t('tournamentDoublesPage.drawCapacity')}</span><strong>{t('tournamentDoublesPage.teamsCount', { count: core.draw_size })}</strong>{Boolean(core.qualification_capacity)&&<small>{t('tournamentDoublesPage.qualificationCapacity',{count:core.qualification_capacity,defaultValue:'Up to {{count}} qualifying teams'})} · {t('tournamentDoublesPage.qualifierSlots',{count:core.qualifier_slots,defaultValue:'{{count}} qualifier places'})}</small>}</article>
          <article><span>{t('tournamentDoublesPage.teamPrizePool')}</span><strong>{formatCurrency(core.announced_team_prize_pool_usd, 'USD')}</strong></article>
          <article><span>{t('tournamentDoublesPage.winnerPoints')}</span><strong>{t('tournamentDoublesPage.pointsEach', { count: formatNumber(core.winner_points) })}</strong></article>
          <article><span>{t('tournamentDoublesPage.yourStatus')}</span><strong>{statusLabel(hub.player_status, t)}</strong></article>
        </section>

        <section className="tlg-detail-panel tlg-entry-lifecycle-panel tlg-doubles-entry-timeline-panel">
          <header className="tlg-detail-panel-head tlg-entry-lifecycle-head">
            <div>
              <span>{t('tournamentDoublesPage.entryKicker')}</span>
              <h2>{t('tournamentDoublesPage.entryTitle')}</h2>
              <p>
                {t('tournamentDoublesPage.entryBody')}
              </p>
            </div>
            <strong className={'tlg-entry-phase phase-' + timeline.phase}>{statusLabel(timeline.phase, t)}</strong>
          </header>

          <div className="tlg-entry-milestones">
            <article className={entryPhaseIndex > 0 ? 'done' : entryPhaseIndex === 0 ? 'current' : ''}>
              <span>1</span>
              <div><strong>{t('tournamentDoublesPage.milestones.registration')}</strong><small>{formatMoment(timeline.registration_open, t, localeTag)}</small></div>
            </article>
            <article className={entryPhaseIndex > 1 ? 'done' : entryPhaseIndex === 1 ? 'current' : ''}>
              <span>2</span>
              <div><strong>{t('tournamentDoublesPage.milestones.marketplace')}</strong><small>{formatMoment(timeline.registration_deadline, t, localeTag)}</small></div>
            </article>
            <article className={entryPhaseIndex > 2 ? 'done' : entryPhaseIndex === 2 ? 'current' : ''}>
              <span>3</span>
              <div><strong>{t('tournamentDoublesPage.milestones.partnership')}</strong><small>{formatMoment(timeline.partnership_deadline, t, localeTag)}</small></div>
            </article>
            <article className={entryPhaseIndex > 3 ? 'done' : entryPhaseIndex === 3 ? 'current' : ''}>
              <span>4</span>
              <div><strong>{t('tournamentDoublesPage.milestones.field')}</strong><small>{formatMoment(timeline.draw_lock, t, localeTag)}</small></div>
            </article>
            <article className={core.draw_published ? 'done' : entryPhaseIndex === 4 ? 'current' : ''}>
              <span>5</span>
              <div><strong>{t('tournamentDoublesPage.milestones.draw')}</strong><small>{core.draw_published ? t('tournamentDoublesPage.milestones.published') : t('tournamentDoublesPage.milestones.afterLock')}</small></div>
            </article>
            <article className={core.draw_published ? 'current' : ''}>
              <span>6</span>
              <div><strong>{t('tournamentDoublesPage.milestones.begins')}</strong><small>{formatMoment(timeline.tournament_start, t, localeTag, false)}</small></div>
            </article>
          </div>

          <div className="tlg-entry-personal-card tlg-doubles-entry-summary">
            <div className="tlg-entry-personal-head">
              <div>
                <span>{t('tournamentDoublesPage.yourStatus')}</span>
                <strong>{statusLabel(hub.player_status, t)}</strong>
              </div>
              <div className="tlg-entry-vacancy-mini">
                <span>{t('tournamentDoublesPage.confirmedTeams', { count: core.confirmed_teams })}</span>
                <span>{t('tournamentDoublesPage.maximumDraw', { count: core.draw_size })}{Boolean(core.qualifier_slots)&&` · ${t('tournamentDoublesPage.qualifierSlots',{count:core.qualifier_slots,defaultValue:'{{count}} qualifier places'})}`}</span>
                <span>{t('tournamentDoublesPage.looking', { count: hub.marketplace.length })}</span>
              </div>
            </div>
            <p className="tlg-entry-passive-note">
              {t('tournamentDoublesPage.aiNote')}
            </p>
          </div>
        </section>

        <section className="tlg-detail-panel">
          <header className="tlg-detail-panel-head tlg-entry-lifecycle-head">
            <div>
              <span>{t('tournamentDoublesPage.scheduleKicker')}</span>
              <h2>{t('tournamentDoublesPage.scheduleTitle')}</h2>
            </div>
          </header>

          {detail?.schedule_slots?.length ? (
            <div className="tlg-detail-schedule-list tlg-detail-schedule-list-expanded">
              {detail.schedule_slots.map((slot) => {
                const dayPlan = buildDoublesDayPlan(slot, draw, t)
                return (
                  <article key={slot.season_week + '-' + slot.phase} className="tlg-detail-schedule-card">
                    <div className="tlg-detail-schedule-card-head">
                      <div>
                        <span>{phaseLabel(slot.phase, t)}</span>
                        <strong>{t('tournamentDoublesPage.monthWeek', { month: MONTHS[slot.calendar_month - 1]?.name ?? slot.calendar_month, week: slot.month_week, seasonWeek: slot.season_week })}</strong>
                      </div>
                      <p>{t('tournamentDoublesPage.weekRange', { range: formatCompetitionWeekRange(slot.season_week) })}</p>
                    </div>

                    <div className="tlg-detail-day-strip" role="table" aria-label={t('tournamentDoublesPage.scheduleAria', { phase: phaseLabel(slot.phase, t) })}>
                      {dayPlan.map((item) => (
                        <div
                          key={item.day}
                          className={'tlg-detail-day-tile tlg-detail-day-tile-' + item.kind}
                          role="row"
                        >
                          <span role="cell">{t('tournamentDoublesPage.day', { day: item.day })}</span>
                          <strong role="cell">{item.date}</strong>
                          <p role="cell">{item.activity}</p>
                        </div>
                      ))}
                    </div>
                  </article>
                )
              })}
            </div>
          ) : (
            <div className="tlg-doubles-empty">
              <strong>{t('tournamentDoublesPage.scheduleLoading')}</strong>
              <p>{t('tournamentDoublesPage.scheduleLoadingBody')}</p>
            </div>
          )}

          <p className="tlg-detail-schedule-note">
            {t('tournamentDoublesPage.scheduleNote')}
          </p>
        </section>

        <section className="tlg-detail-panel">
          <header className="tlg-detail-panel-head">
            <div><span>{t('tournamentDoublesPage.entrySection')}</span><h2>{t('tournamentDoublesPage.partnerStatus')}</h2></div>
          </header>

          <div className="tlg-doubles-my-status">
            <div>
              <span className={`tlg-doubles-status-chip status-${hub.player_status}`}>{statusLabel(hub.player_status, t)}</span>
              {hub.my_team ? (
                <>
                  <h3>{hub.my_team.partner_name}</h3>
                  <p>
                    {t('tournamentDoublesPage.partner')} · {t('tournamentDoublesPage.doublesPoints', { count: formatNumber(hub.my_team.partner_doubles_points) })}
                    {hub.my_team.seed_number ? ` · ${t('tournamentDoublesPage.seed', { seed: hub.my_team.seed_number })}` : ''}
                  </p>
                </>
              ) : listingActive ? (
                <>
                  <h3>{t('tournamentDoublesPage.listedTitle')}</h3>
                  <p>{t('tournamentDoublesPage.listedBody', { name: tournament.name })}</p>
                </>
              ) : (
                <>
                  <h3>{t('tournamentDoublesPage.noPartnership')}</h3>
                  <p>{t('tournamentDoublesPage.noPartnershipBody')}</p>
                </>
              )}
              {!hub.availability.available && (
                <p className="tlg-doubles-availability-warning">
                  <XCircle size={14} />
                  Blocked by {hub.availability.blocking_tournament
                    ? `${hub.availability.blocking_tournament}${hub.availability.blocking_city ? ` in ${hub.availability.blocking_city}` : ''}`
                    : hub.availability.reason.replaceAll('_',' ')}.
                </p>
              )}
            </div>

            <div className="tlg-doubles-my-actions">
              {!hasLiveTeam && !listingActive && (
                <button type="button" className="tlg-detail-primary-button" disabled={!canList || busyKey !== null} onClick={() => void setLooking(true)}>
                  <UserPlus size={15} /> {busyKey === 'listing-on' ? t('tournamentDoublesPage.adding') : t('tournamentDoublesPage.lookPartner')}
                </button>
              )}
              {!hasLiveTeam && listingActive && (
                <button type="button" className="tlg-detail-secondary-button" disabled={!timeline.can_cancel_listing || busyKey !== null} onClick={() => void setLooking(false)}>
                  <UserMinus size={15} /> {busyKey === 'listing-off' ? t('tournamentDoublesPage.removing') : t('tournamentDoublesPage.stopLooking')}
                </button>
              )}
              {hasLiveTeam && (
                <button type="button" className="tlg-detail-secondary-button" disabled={busyKey !== null} onClick={() => void withdrawTeam()}>
                  <UserMinus size={15} />
                  {busyKey === 'withdraw-team'
                    ? t('tournamentDoublesPage.processing')
                    : core.draw_published || timeline.draw_locked
                      ? t('tournamentDoublesPage.withdrawTeam')
                      : t('tournamentDoublesPage.leavePartnership')}
                </button>
              )}
            </div>
          </div>

          {error && <div className="tlg-detail-inline-error"><XCircle size={14} /> {error}</div>}
        </section>

        {hub.incoming_invitations.length > 0 && (
          <section className="tlg-detail-panel">
            <header className="tlg-detail-panel-head">
              <div><span>{t('tournamentDoublesPage.actionRequired')}</span><h2>{t('tournamentDoublesPage.invitations')}</h2></div>
            </header>
            <div className="tlg-doubles-invitations">
              {hub.incoming_invitations.map((invitation) => (
                <article key={invitation.id}>
                  <div className="tlg-doubles-invite-player">
                    <CountryFlag countryCode={invitation.country_code} width={24} height={16} />
                    <div>
                      <strong>{invitation.partner_name}</strong>
                      <span>{t('tournamentDoublesPage.expires', { count: formatNumber(invitation.doubles_points), time: formatMoment(invitation.expires_at_game, t, localeTag) })}</span>
                    </div>
                  </div>
                  <div className="tlg-doubles-invite-actions">
                    <button type="button" className="tlg-detail-primary-button" disabled={!timeline.can_respond_invitation || busyKey !== null} onClick={() => void respond(invitation.id,true)}>
                      <CheckCircle2 size={14} /> {t('tournamentDoublesPage.accept')}
                    </button>
                    <button type="button" className="tlg-detail-secondary-button" disabled={!timeline.can_respond_invitation || busyKey !== null} onClick={() => void respond(invitation.id,false)}>
                      {t('tournamentDoublesPage.decline')}
                    </button>
                  </div>
                </article>
              ))}
            </div>
          </section>
        )}

        {hub.outgoing_invitations.length > 0 && (
          <section className="tlg-detail-panel">
            <header className="tlg-detail-panel-head">
              <div><span>{t('tournamentDoublesPage.pending')}</span><h2>{t('tournamentDoublesPage.sentInvitations')}</h2></div>
            </header>
            <div className="tlg-doubles-outgoing">
              {hub.outgoing_invitations.map((invitation) => (
                <article key={invitation.id}>
                  <CountryFlag countryCode={invitation.country_code} width={24} height={16} />
                  <div>
                    <strong>{invitation.partner_name}</strong>
                    <span>{t('tournamentDoublesPage.waitingResponse', { time: formatMoment(invitation.expires_at_game, t, localeTag) })}</span>
                  </div>
                  <button type="button" className="tlg-detail-secondary-button" disabled={busyKey !== null} onClick={() => void cancelInvitation(invitation.id)}>
                    {t('tournamentDoublesPage.cancel')}
                  </button>
                </article>
              ))}
            </div>
          </section>
        )}

        <section className="tlg-detail-panel">
          <header className="tlg-detail-panel-head">
            <div><span>{t('tournamentDoublesPage.marketplaceKicker')}</span><h2>{t('tournamentDoublesPage.marketplaceTitle')}</h2></div>
          </header>

          <p className="tlg-doubles-market-note">
            {t('tournamentDoublesPage.marketplaceBody', { name: tournament.name })}
          </p>

          {hub.marketplace.length === 0 ? (
            <div className="tlg-doubles-empty">
              <strong>{t('tournamentDoublesPage.noListings')}</strong>
              <p>{t('tournamentDoublesPage.listingsUntil', { time: formatMoment(timeline.registration_deadline, t, localeTag) })}</p>
            </div>
          ) : (
            <div className="tlg-doubles-market-list">
              {hub.marketplace.map((partner) => {
                const pending = outgoingByPartner.get(partner.player_id)
                return (
                  <article key={partner.player_id} className={partner.is_me ? 'is-me' : ''}>
                    <div className="tlg-doubles-market-player">
                      <CountryFlag countryCode={partner.country_code} width={26} height={18} />
                      <div>
                        <strong>{partner.first_name} {partner.last_name}{partner.is_me ? ` · ${t('tournamentDoublesPage.you')}` : ''}</strong>
                        <span>{partner.playing_style}{partner.surface_match ? ` · ${t('tournamentDoublesPage.prefers', { surface: tournament.surface })}` : partner.preferred_surface ? ` · ${t('tournamentDoublesPage.prefers', { surface: partner.preferred_surface })}` : ''}</span>
                      </div>
                    </div>
                    <div className="tlg-doubles-market-metrics">
                      <span><small>{t('tournamentDoublesPage.doublesLabel')}</small><b>{rankLabel(partner.doubles_rank, partner.doubles_points, t, formatNumber)}</b></span>
                      <span><small>{t('tournamentDoublesPage.singlesLabel')}</small><b>{rankLabel(partner.singles_rank, partner.singles_points, t, formatNumber)}</b></span>
                      <span><small>{t('tournamentDoublesPage.atEvent')}</small><b>{singlesParticipationLabel(partner.singles_participation, t)}</b></span>
                      <span><small>{t('tournamentDoublesPage.history')}</small><b>{t('tournamentDoublesPage.eventsTitles', { events: formatNumber(partner.doubles_events), titles: formatNumber(partner.doubles_titles) })}</b></span>
                    </div>
                    <div className="tlg-doubles-market-action">
                      {partner.is_me ? (
                        <span className="tlg-doubles-you-chip">{t('tournamentDoublesPage.yourListing')}</span>
                      ) : pending ? (
                        <button type="button" className="tlg-detail-secondary-button" disabled onClick={() => undefined}>{t('tournamentDoublesPage.invitationPending')}</button>
                      ) : (
                        <button type="button" className="tlg-detail-primary-button" disabled={!canInvite || busyKey !== null} onClick={() => void invite(partner.player_id)}>
                          <Send size={14} /> {busyKey === `invite-${partner.player_id}` ? t('tournamentDoublesPage.sending') : t('tournamentDoublesPage.invite')}
                        </button>
                      )}
                    </div>
                  </article>
                )
              })}
            </div>
          )}
        </section>

        {!core.draw_published && (
          <section className="tlg-detail-panel">
            <header className="tlg-detail-panel-head">
              <div><span>{t('tournamentDoublesPage.fieldKicker')}</span><h2>{t('tournamentDoublesPage.fieldTitle')}</h2></div>
            </header>

            {hub.teams.length === 0 ? (
            <div className="tlg-doubles-empty">
              <strong>{t('tournamentDoublesPage.noTeams')}</strong>
              <p>{t('tournamentDoublesPage.noTeamsBody')}</p>
            </div>
          ) : (
            <div className="tlg-doubles-team-list">
              {hub.teams.map((team, index) => (
                <article key={team.id}>
                  <span className="tlg-doubles-team-order">{team.seed_number ? `#${team.seed_number}` : index + 1}</span>
                  <div>
                    <strong>{team.player1_name} / {team.player2_name}</strong>
                    <span>{t('tournamentDoublesPage.establishedPoints', { points: formatNumber(team.combined_doubles_points), strength: formatNumber(team.entry_strength) })}</span>
                  </div>
                  <span className={`tlg-doubles-entry-chip status-${team.status}`}>{statusLabel(team.status, t)}</span>
                </article>
              ))}
            </div>
            )}
          </section>
        )}

        {core.draw_published && draw.length > 0 && (<>
          {draw.some(m=>m.round_number===101)&&<DoublesPublishedDrawTree qualification matches={draw.filter(m=>m.round_number>=101)} teams={hub.teams} currentPlayerId={player?.id ?? null} onOpenMatch={setSelectedMatchId} />}
          <DoublesPublishedDrawTree matches={draw.filter(m=>m.round_number<101)} teams={hub.teams} currentPlayerId={player?.id ?? null} onOpenMatch={setSelectedMatchId} />
        </>)}

        <DoublesMatchDetails match={selectedMatch} draw={draw} contextLabel={tournament.name} onClose={closeSelectedMatch} />

        {core.draw_published && activeOwnDrawMatch && player?.id && (
          <section className="tlg-detail-panel tlg-doubles-own-tactic-panel">
            <header className="tlg-detail-panel-head">
              <div>
                <span>{t('tournamentDoublesPage.yourMatch')}</span>
                <h2>{t('tournamentDoublesPage.matchNumber', { round: activeOwnDrawMatch.round_label, match: activeOwnDrawMatch.match_number })}</h2>
                <p>{doublesScheduleLabel(activeOwnDrawMatch, t)}</p>
              </div>
            </header>
            <DoublesMatchTacticPanel matchId={activeOwnDrawMatch.match_id} currentPlayerId={player.id} />
          </section>
        )}

        <section className="tlg-detail-panel tlg-doubles-rewards-panel">
          <header className="tlg-detail-panel-head">
            <div><span>{t('tournamentDoublesPage.rewardsKicker')}</span><h2>{t('tournamentDoublesPage.rewardsTitle')}</h2></div>
          </header>
          <div className="tlg-doubles-rules-strip">
            <span>{t('tournamentDoublesPage.splitRule')}</span>
            <span>{t('tournamentDoublesPage.fatigueRule', { percent: formatNumber(Math.round(core.fatigue_multiplier * 100)) })}</span>
            <span>{t('tournamentDoublesPage.wearRule', { percent: formatNumber(Math.round(core.equipment_wear_multiplier * 100)) })}</span>
            <span>{t('tournamentDoublesPage.recoveryRule', { hours: formatNumber(Math.round(core.minimum_recovery_minutes / 60)) })}</span>
          </div>
          <div className="tlg-detail-rewards-table tlg-doubles-rewards-table">
            <div className="tlg-detail-rewards-row tlg-detail-rewards-head">
              <span>{t('tournamentDoublesPage.finishingStage')}</span><span>{t('tournamentDoublesPage.pointsColumn')}</span><span>{t('tournamentDoublesPage.teamPrize')}</span><span>{t('tournamentDoublesPage.perPlayer')}</span>
            </div>
            {(core.reward_rows ?? []).map((row) => (
              <div key={row.stage_code} className="tlg-detail-rewards-row">
                <strong data-mobile-label={t('tournamentDoublesPage.finishingStage')}>{row.stage_label}</strong>
                <span data-mobile-label={t('tournamentDoublesPage.pointsColumn')}>{formatNumber(row.ranking_points)}</span>
                <span data-mobile-label={t('tournamentDoublesPage.teamPrize')}>{formatCurrency(row.team_prize_usd, 'USD')}</span>
                <span data-mobile-label={t('tournamentDoublesPage.perPlayer')}>{formatCurrency(row.player_prize_usd, 'USD')}</span>
              </div>
            ))}
          </div>
        </section>
      </div>
    </GameLayout>
  )
}
