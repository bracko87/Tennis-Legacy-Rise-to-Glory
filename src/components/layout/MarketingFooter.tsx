/**
 * MarketingFooter.tsx
 *
 * Shared public footer.
 */

import { useEffect, useState, type ReactNode } from 'react'
import { useTranslation } from 'react-i18next'
import { createPortal } from 'react-dom'
import {
  Link,
  useNavigate,
} from 'react-router'
import { Clock3, X } from 'lucide-react'
import '../../styles/marketing-premium-dialog.css'
import PremiumBenefitsGuide from '../marketing/PremiumBenefitsGuide'
import FacebookLink from './FacebookLink'
import DesktopDownloads from '../marketing/DesktopDownloads'

import { useGameClock } from '../../hooks/useGameClock'
import { supabase } from '../../lib/supabase'
import usePublicRegistrationStatus from '../../hooks/usePublicRegistrationStatus'

const FOOTER_LOGO_URL =
  'https://cwfznmroiqcyhfkfcrow.supabase.co/storage/v1/object/sign/Admin/Branding/logo%20333.png?token=eyJraWQiOiJmYWIyM2E5ZS02NDA1LTQxNjUtODVmNC0wNzZjZjA4NDgyYmQiLCJhbGciOiJIUzUxMiJ9.eyJ1cmwiOiJBZG1pbi9CcmFuZGluZy9sb2dvIDMzMy5wbmciLCJzY29wZSI6ImRvd25sb2FkIiwiaWF0IjoxNzg3OTQ1MDc5LCJleHAiOjQ5MTAwMDkwNzl9.Q7Ocay_B1kouWo_XmmgtVcGOCh0xtzhzaIm713AhU-ci-xJPY3JanaT3xhdkptAuKV5kUJGHov34fSM2TGjmcQ'

const NEXT_QUEST_STUDIO_URL = 'https://www.nextqueststudio.net/'
const PROPELOTON_URL = 'https://propelotonmanager.com/?source=tennis_legacy'
export interface MarketingFooterProps {
  readonly children?: ReactNode
  readonly holiday?: boolean
}

export default function MarketingFooter({
  children,
  holiday = false,
}: MarketingFooterProps) {
  const navigate = useNavigate()
  const { t } = useTranslation()
  const clock = useGameClock()
  const registrationAvailability = usePublicRegistrationStatus()
  const [pricingOpen, setPricingOpen] = useState(false)

  useEffect(() => {
    if (!pricingOpen) return
    const handleKey = (event: KeyboardEvent) => { if (event.key === 'Escape') setPricingOpen(false) }
    window.addEventListener('keydown', handleKey)
    return () => window.removeEventListener('keydown', handleKey)
  }, [pricingOpen])

  function recordCrossGameClick() {
    void supabase.rpc('record_cross_game_referral_event_v1', {
      p_event_type: 'outgoing_click',
      p_source_game: 'tennis_legacy',
      p_destination_game: 'propeloton_manager',
      p_surface: 'marketing_footer',
    })
  }

  const goToSection = (
    sectionId: string,
  ) => {
    navigate('/')

    window.setTimeout(() => {
      document
        .getElementById(sectionId)
        ?.scrollIntoView({
          behavior: 'smooth',
          block: 'start',
        })
    }, 100)
  }

  return (
    <footer className="tlg-marketing-footer" style={holiday ? { position: "relative", paddingBottom: 24 } : undefined}>
      <div className="tlg-marketing-footer-glow" />

      <div className="tlg-marketing-footer-inner">
        <div className="tlg-footer-main">
          <div className="tlg-footer-brand-column">
            <Link
              to="/"
              className="tlg-footer-brand"
            >
              <span className="tlg-footer-brand-icon">
                <img
                  src={FOOTER_LOGO_URL}
                  alt=""
                  aria-hidden="true"
                  style={{
                    width: '100%',
                    height: '100%',
                    objectFit: 'contain',
                  }}
                />
              </span>

              <span>
                <strong>Tennis Legacy</strong>
                <small>Rise to Glory</small>
              </span>
            </Link>

            <p className="tlg-footer-description">
              A persistent multiplayer tennis
              management world where every decision
              shapes the career, reputation and legacy
              of your professional player.
            </p>

            <div
              className="tlg-footer-time"
              aria-live="polite"
            >
              <Clock3 size={17} />

              <div>
                <span>In-game time</span>
                <strong>
                  Season {clock.season} · {clock.month}{' '}
                  {clock.day} · {clock.formattedTime}
                </strong>
              </div>
            </div>

            <DesktopDownloads compact />
            <div style={{ marginTop: 12 }}><FacebookLink /></div>
          </div>

          <div className="tlg-footer-links-grid">
            <FooterColumn title="Explore">
              <Link to="/">Home</Link>
              <a href="/about/">About the Game</a>
              <a href="/features/">Game Features</a>
              <a href="/how-to-play/">How to Play</a>

              <button
                type="button"
                onClick={() =>
                  goToSection('features')
                }
              >
                Features
              </button>

              <button
                type="button"
                onClick={() =>
                  goToSection('game-world')
                }
              >
                Game World
              </button>

              <Link to="/login">
                Sign In
              </Link>

              {registrationAvailability === 'open' ? (
                <Link to="/register">{t('authPages.login.createAccount')}</Link>
              ) : registrationAvailability === 'closed' ? (
                <span>{t('authPages.login.registrationClosed')}</span>
              ) : null}
            </FooterColumn>

            <FooterColumn title="The Game">
              <span>ATP World</span>
              <span>WTA World</span>
              <span>Global Rankings</span>
              <span>Tournaments</span>
              <span>Career Records</span>
              <button id="premium" type="button" className="tlg-footer-pricing-link" onClick={() => setPricingOpen(true)}>
                {t('home.premium.eyebrow')}
              </button>
            </FooterColumn>

            <FooterColumn title="Support & Legal">
              <span>Help Center</span>
              <span>Community Guidelines</span>
              <span>Fair Play</span>
              <span>Privacy</span>
              <span>Terms</span>
              <Link to="/legal/refunds">Refund & Cancellation Policy</Link>
            </FooterColumn>
          </div>
        </div>

        {pricingOpen && createPortal((
          <div className="tlg-pricing-backdrop" role="presentation" onMouseDown={(event) => { if (event.target === event.currentTarget) setPricingOpen(false) }}>
            <section className="tlg-pricing-dialog" role="dialog" aria-modal="true" aria-labelledby="tlg-pricing-dialog-title">
              <button className="tlg-pricing-close" type="button" aria-label={t('home.premium.close', { defaultValue: 'Close' })} onClick={() => setPricingOpen(false)}><X size={21} /></button>
              <span className="tlg-pricing-eyebrow">{t('home.premium.eyebrow')}</span>
              <h2 id="tlg-pricing-dialog-title">{t('home.premium.title')}</h2>
              <p className="tlg-pricing-description">{t('home.premium.description')}</p>
              <div className="tlg-pricing-plans">
                {[
                  { label: t('home.premium.monthly'), price: '€3.29', period: '1', note: t('home.premium.monthlyCoins'), billing: t('home.premium.everyMonth'), badge: null },
                  { label: t('home.premium.threeMonths'), price: '€9.49', period: '3', note: t('home.premium.threeCoins'), billing: t('home.premium.everyThree'), badge: t('home.premium.mostPopular') },
                  { label: t('home.premium.annual'), price: '€33.49', period: '12', note: t('home.premium.annualCoins'), billing: t('home.premium.annualPrice'), badge: t('home.premium.save15') },
                ].map((plan) => (
                  <article className="tlg-pricing-plan" key={plan.period}>
                    {plan.badge && <span className="tlg-pricing-plan-badge">{plan.badge}</span>}
                    <h3>{plan.label}</h3>
                    <strong>{plan.price}</strong>
                    <small>{plan.billing}</small>
                    <span>{plan.note}</span>
                  </article>
                ))}
              </div>
              <PremiumBenefitsGuide placement="dialog" />
              <p className="tlg-pricing-note">{t('home.premium.note')}</p>
              <div className="tlg-pricing-actions">
                {registrationAvailability === 'open' ? (
                  <Link to="/register" onClick={() => setPricingOpen(false)}>{t('authPages.login.createAccount')}</Link>
                ) : registrationAvailability === 'closed' ? (
                  <p role="status">{t('authPages.login.registrationClosed')}</p>
                ) : null}
              </div>
            </section>
          </div>
        ), document.body)}

        {children && (
          <div className="tlg-footer-extra">
            {children}
          </div>
        )}

        <div
          style={{
            marginTop: 18,
            paddingTop: 14,
            borderTop: '1px solid rgba(255,255,255,.09)',
            fontSize: 12,
          }}
        >
          <span style={{ color: 'rgba(255,255,255,.55)' }}>Also from our studio: </span>
          <a
            href={PROPELOTON_URL}
            target="_blank"
            rel="noreferrer"
            onClick={recordCrossGameClick}
            style={{ color: '#8bd1f6', fontWeight: 800, textDecoration: 'none' }}
          >
            ProPeloton Manager ↗
          </a>
        </div>

        <div className="tlg-footer-bottom">
          <p>
            Tennis Legacy: Rise to Glory · Online
            multiplayer tennis management simulation.
            <span style={{ display: 'block', marginTop: 6 }}>Game version: 1.1.9</span>
          </p>

          <div className="tlg-footer-company-credit">
            <p>
              Tennis Legacy is published and operated by{' '}
              <a
                href={NEXT_QUEST_STUDIO_URL}
                target="_blank"
                rel="noreferrer"
              >
                Next Quest Studio
              </a>.
            </p>
            <p>
              © {new Date().getFullYear()}{' '}
              <a
                href={NEXT_QUEST_STUDIO_URL}
                target="_blank"
                rel="noreferrer"
              >
                Next Quest Studio
              </a>. All rights reserved.
            </p>
            <p>
              Vote for us: <a
                href="https://browsergames.cc/vote/244?code=bg-enEJr8YW"
                title="Browsergame Links"
                target="_blank"
                rel="noopener noreferrer"
              >
                Vote4Us
              </a>
              {' · '}
              <a href="https://www.onlinesportmanagers.com/game-profile/tennis-239-tennis-legacy-rise-to-glory/" target="_blank" rel="sponsored noopener noreferrer">OnlineSportManagers</a>
              {' · '}
              <a href="https://slowden.com/games/tennis-legacy-rise-to-glory/" target="_blank" rel="noopener noreferrer">SlowDen</a>
              {' · '}
              <a href="https://webgame.jp?voted=4010" target="_blank" rel="noopener" title="Vote for Tennis Legacy: Rise to Glory on WebGameJp">WebGameJp</a>
              {' · '}
              <a href="https://browsergamestop.com/vote/tennis-legacy-rise-to-glory" target="_blank" rel="noopener noreferrer" title="Vote for Tennis Legacy: Rise to Glory on BrowserGamesTop">BrowserGamesTop</a>
              <br />
              <a href="https://webgamecharts.com/vote/tennis-legacy-rise-to-glory" target="_blank" rel="noopener noreferrer" title="Vote for Tennis Legacy: Rise to Glory on Web Game Charts">Web Game Charts</a>
              {' · '}
              <a href="https://browsermmorpg.com/game-tennis-legacy-%e2%80%93-rise-to-glory--2039" target="_blank" rel="noopener noreferrer">BrowserMMORPG</a>
              {' · '}
              <a href="https://www.arena-top100.com/index.php?a=in&amp;u=bracko87" target="_blank" rel="noopener noreferrer">Arena Top100</a>
              {' · '}
              <a href="https://www.browsergameradar.com/vote/tennis-legacy-rise-to-glory" target="_blank" rel="noopener noreferrer" title="Vote for Tennis Legacy: Rise to Glory on Browser Game Radar">Browser Game Radar</a>
            </p>
          </div>
        </div>
      </div>
      {holiday && (
        <div aria-hidden="true" style={{ pointerEvents: "none", position: "absolute", left: 0, right: 0, bottom: 0, height: 20 }}>
          <svg style={{ display: "block", width: "100%", height: "100%" }} viewBox="0 0 240 20" preserveAspectRatio="none">
            <path d="M0 11 Q10 2 20 9 T40 8 T60 12 T80 5 T100 10 T120 6 T140 11 T160 7 T180 12 T200 5 T220 9 T240 8 V20 H0Z" fill="#dbeaf5" />
            <path d="M0 14 Q12 8 24 13 T48 12 T72 15 T96 10 T120 13 T144 11 T168 14 T192 10 T216 13 T240 12 V20 H0Z" fill="#f8fcff" />
          </svg>
        </div>
      )}
    </footer>
  )
}

interface FooterColumnProps {
  readonly title: string
  readonly children: ReactNode
}

function FooterColumn({
  title,
  children,
}: FooterColumnProps) {
  return (
    <div className="tlg-footer-column">
      <h3>{title}</h3>

      <div className="tlg-footer-column-links">
        {children}
      </div>
    </div>
  )
}
