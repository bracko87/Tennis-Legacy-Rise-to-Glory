import { useEffect, useState } from 'react'
import { createPortal } from 'react-dom'

import { useGameClock } from '../../hooks/useGameClock'
import { supabase } from '../../lib/supabase'
import '../../styles/home-live-enhancements.css'

// Anonymous visitors may sign only these three gallery images via the scoped storage policy.
const CAREER_STACK_PATHS = [
  'Branding/tennis 001.png',
  'Branding/tennis 002.png',
  'Branding/tennis 003.png',
] as const

const CAREER_OVERVIEW_IMAGE_URL = 'https://cwfznmroiqcyhfkfcrow.supabase.co/storage/v1/object/sign/Admin/Branding/Profile%20one%20image.png?token=eyJraWQiOiJmYWIyM2E5ZS02NDA1LTQxNjUtODVmNC0wNzZjZjA4NDgyYmQiLCJhbGciOiJIUzUxMiJ9.eyJ1cmwiOiJBZG1pbi9CcmFuZGluZy9Qcm9maWxlIG9uZSBpbWFnZS5wbmciLCJzY29wZSI6ImRvd25sb2FkIiwiaWF0IjoxNzg5Mzc0Mzc3LCJleHAiOjQ5MTE0MzgzNzd9.8eAFbuK0uBHY8PFzF87wYaglFqTH41U5NbsAsayUO4I_p1D2gy5L38ytKH_X6uHXeeTTaXpahbPr7N-qdwyDJw'

interface PublicHomeStats {
  active_players: number | string
  total_tournaments: number | string
  matches_completed: number | string
  countries_represented: number | string
}

function setText(selector: string, value: string) {
  const element = document.querySelector<HTMLElement>(selector)
  if (element) element.textContent = value
}

function formatStat(value: number | string) {
  const numeric = Number(value)
  return Number.isFinite(numeric) ? numeric.toLocaleString('en-US') : '—'
}

export default function HomeLiveEnhancements() {
  const clock = useGameClock()
  const [careerPanel, setCareerPanel] = useState<HTMLElement | null>(null)
  const [careerStackUrls, setCareerStackUrls] = useState<string[]>([])
  const [careerStackFront, setCareerStackFront] = useState(0)
  const [loadedCareerSlides, setLoadedCareerSlides] = useState<Record<number, boolean>>({})
  const careerSlides = [CAREER_OVERVIEW_IMAGE_URL, ...CAREER_STACK_PATHS.map((_, index) => careerStackUrls[index] || '')]
  const careerStackReady = careerSlides.every((url, index) => Boolean(url) && loadedCareerSlides[index])

  // Rotate only once all four images are ready; keep the original preview on failure.
  useEffect(() => {
    if (!careerStackReady) {
      setCareerStackFront(0)
      return
    }
    const reducedMotion = window.matchMedia('(prefers-reduced-motion: reduce)')
    const timer = window.setInterval(() => {
      if (document.hidden || reducedMotion.matches || careerPanel?.matches(':hover')) return
      setCareerStackFront((current) => (current + 1) % (CAREER_STACK_PATHS.length + 1))
    }, 4000)
    return () => window.clearInterval(timer)
  }, [careerStackReady, careerPanel])

  function markCareerSlide(index: number, loaded: boolean) {
    setLoadedCareerSlides((current) => current[index] === loaded ? current : { ...current, [index]: loaded })
  }

  useEffect(() => {
    let active = true

    async function loadCareerStack() {
      try {
        const { data, error } = await supabase.storage.from('Admin')
          .createSignedUrls([...CAREER_STACK_PATHS], 3600)
        if (!active || error || !data) return
        setCareerStackUrls(data.map((entry) => entry?.signedUrl && !entry.error ? entry.signedUrl : ''))
      } catch {
        // The original front screenshot remains visible if decorative layers fail.
      }
    }

    void loadCareerStack()
    const refresh = window.setInterval(() => void loadCareerStack(), 45 * 60 * 1000)
    return () => { active = false; window.clearInterval(refresh) }
  }, [])

  useEffect(() => {
    const panel = document.querySelector<HTMLElement>('.tlg-career-control-panel')
    if (!panel) return
    panel.classList.add('tlg-career-control-panel-live-image')
    setCareerPanel(panel)

    return () => {
      panel.classList.remove('tlg-career-control-panel-live-image')
      setCareerPanel(null)
    }
  }, [])

  useEffect(() => {
    let active = true

    async function loadStats() {
      const { data, error } = await supabase.rpc('get_public_home_stats_v1')
      if (!active) return

      const row = (Array.isArray(data) ? data[0] : data) as PublicHomeStats | null
      if (error || !row) {
        document.querySelectorAll<HTMLElement>('.tlg-stat-card-helper').forEach((element) => {
          element.textContent = 'Live data temporarily unavailable'
        })
        return
      }

      const values = [
        row.active_players,
        row.total_tournaments,
        row.matches_completed,
        row.countries_represented,
      ]

      document.querySelectorAll<HTMLElement>('.tlg-statistics-grid .tlg-stat-card').forEach((card, index) => {
        const value = card.querySelector<HTMLElement>('.tlg-stat-card-value')
        const helper = card.querySelector<HTMLElement>('.tlg-stat-card-helper')
        if (value && values[index] !== undefined) value.textContent = formatStat(values[index])
        if (helper) helper.textContent = 'Live from the game database'
      })

      setText(
        '.tlg-statistics-heading > p',
        'Live figures from the current Tennis Legacy game world, refreshed whenever this page is opened.',
      )
    }

    void loadStats()
    const refreshTimer = window.setInterval(() => void loadStats(), 5 * 60 * 1000)

    return () => {
      active = false
      window.clearInterval(refreshTimer)
    }
  }, [])

  useEffect(() => {
    if (clock.loading || clock.error) return

    const dateLabel = `Season ${clock.season} · ${clock.month} ${clock.day}`

    setText('.tlg-hero-floating-season strong', dateLabel)
    setText('.tlg-hero-floating-season small', clock.formattedTime)

    setText('.tlg-game-clock-date span', `Season ${clock.season}`)
    setText('.tlg-game-clock-date strong', `${clock.month} ${clock.day}`)
    setText('.tlg-game-clock-date time', clock.formattedTime)

    const liveLabel = document.querySelector<HTMLElement>('.tlg-game-clock-live')
    if (liveLabel) {
      const dot = liveLabel.querySelector('span')
      liveLabel.textContent = ''
      if (dot) liveLabel.appendChild(dot)
      liveLabel.append(clock.speedMultiplier === 0 ? ' Game time paused' : ' Live game time')
    }

    document.querySelectorAll<HTMLElement>('.tlg-season-months > span').forEach((month, index) => {
      month.classList.toggle('tlg-season-month-active', index === clock.monthIndex)
    })

    setText(
      '.tlg-game-clock-note',
      clock.speedMultiplier === 0
        ? 'Game time paused for the official launch on 1 December 2026. The saved speed is 2×.'
        : `Connected to the centralized game clock at ${clock.speedMultiplier}× real-time speed.`,
    )
  }, [clock.day, clock.error, clock.formattedTime, clock.loading, clock.month, clock.monthIndex, clock.season, clock.speedMultiplier])

  return careerPanel
    ? createPortal(
        <div className="tlg-career-control-live-stack">
          {/* Keep the original aspect ratio throughout the rotation to prevent layout shifts. */}
          <img
            className="tlg-career-control-live-image tlg-career-control-stack-sizer"
            src={CAREER_OVERVIEW_IMAGE_URL}
            alt=""
            aria-hidden="true"
          />
          {careerSlides.map((url, index) => {
            if (!url) return null
            const front = careerStackReady ? careerStackFront : 0
            const depth = (index - front + careerSlides.length) % careerSlides.length
            // Preserve the original ordering of the three rear layers.
            const position = depth === 0 ? 0 : depth
            return (
              <img
                key={index}
                className={`tlg-career-control-stack-slide ${position === 0 ? 'tlg-career-control-live-image' : `tlg-career-control-stack-back tlg-career-control-stack-back-${position}`}`}
                src={url}
                alt={position === 0 ? (index === 0 ? 'Tennis Legacy player profile overview' : `Tennis Legacy game screenshot ${index}`) : ''}
                aria-hidden={position !== 0}
                onLoad={() => markCareerSlide(index, true)}
                onError={() => markCareerSlide(index, false)}
              />
            )
          })}
        </div>,
        careerPanel,
      )
    : null
}
