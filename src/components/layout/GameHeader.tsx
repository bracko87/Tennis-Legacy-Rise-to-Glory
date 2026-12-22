import {
  Bell,
  BookOpen,
  ChevronDown,
  Crown,
  Menu,
  Mail,
  Settings,
  UserPlus,
} from 'lucide-react'
import { useEffect, useRef, useState } from 'react'
import { useTranslation } from 'react-i18next'
import { useLocation, useNavigate } from 'react-router'

import { useAuth } from '../../auth/AuthContext'
import { useCommerce } from '../../hooks/useCommerce'
import { useGuestTrialDisplay } from '../../hooks/useGuestTrialDisplay'
import useUnreadNotificationCount from '../../hooks/useUnreadNotificationCount'
import { useLocalization } from '../../i18n/LocalizationProvider'
import { supabase } from '../../lib/supabase'
import CountryFlag from '../common/CountryFlag'
import TennisVotePreview, { isTennisVotePreview, tennisVoteLiveEnabled } from './TennisVotePreview'

export interface GameHeaderProps {
  title: string
  subtitle?: string
  onToggleSidebarMobile?: () => void
  mobileNavigationOpen?: boolean
}

function getCountryName(code: string | undefined, localeTag: string, fallback: string) {
  if (!code) return fallback
  try {
    return new Intl.DisplayNames([localeTag], { type: 'region' }).of(code) ?? code
  } catch {
    return code
  }
}

export default function GameHeader({
  onToggleSidebarMobile,
  mobileNavigationOpen = false,
}: GameHeaderProps) {
  const { t } = useTranslation()
  const { localeTag, formatNumber } = useLocalization()
  const navigate = useNavigate()
  const location = useLocation()
  const { user, player, signOut } = useAuth()
  const voteAvailable = Boolean(user?.id) && (isTennisVotePreview() || tennisVoteLiveEnabled)
  const openVote = voteAvailable && new URLSearchParams(location.search).get('notificationAction') === 'vote'
  useEffect(() => {
    if (!openVote) return
    const params = new URLSearchParams(location.search)
    params.delete('notificationAction')
    const search = params.toString()
    navigate({pathname:location.pathname,search:search ? '?'+search : '',hash:location.hash},{replace:true})
  },[openVote,location.pathname,location.search,location.hash,navigate])
  const guestTrial = useGuestTrialDisplay()
  const { isPremium } = useCommerce()
  const { unreadCount } = useUnreadNotificationCount()
  const [blogUnread, setBlogUnread] = useState(0)
  useEffect(() => {
    let active = true
    setBlogUnread(0)
    if (!user?.id) return
    async function refreshBlog() {
      try {
        const { data, error } = await supabase.rpc('tl_blog_unread_count_v1')
        if (active && !error) setBlogUnread(Math.max(0, Number(data) || 0))
      } catch { /* Blog availability must not interrupt gameplay. */ }
    }
    void refreshBlog()
    const timer = window.setInterval(refreshBlog, 60000)
    window.addEventListener('tl-blog-read', refreshBlog)
    return () => { active = false; window.clearInterval(timer); window.removeEventListener('tl-blog-read', refreshBlog) }
  }, [user?.id])
  const [supportUnread, setSupportUnread] = useState(0)
  useEffect(() => {
    let active = true
    setSupportUnread(0)
    if (!user?.id) return
    async function refreshSupport() {
      const { data, error } = await supabase.rpc('get_bug_support_unread_count_v1')
      if (active && !error) setSupportUnread(Math.max(0, Number(data) || 0))
    }
    void refreshSupport()
    const timer = window.setInterval(() => void refreshSupport(), 15000)
    window.addEventListener('tlg-support-inbox-changed', refreshSupport)
    return () => { active = false; window.clearInterval(timer); window.removeEventListener('tlg-support-inbox-changed', refreshSupport) }
  }, [user?.id])
  const [officialUnread, setOfficialUnread] = useState(0)
  useEffect(() => {
    let active = true
    setOfficialUnread(0)
    if (!user?.id) return
    async function refreshOfficial() {
      const { count, error } = await supabase.from('official_inbox_messages')
        .select('id', { count: 'exact', head: true }).is('read_at', null)
      if (active && !error) setOfficialUnread(count ?? 0)
    }
    void refreshOfficial()
    const timer = window.setInterval(() => void refreshOfficial(), 15000)
    window.addEventListener('tlg-support-inbox-changed', refreshOfficial)
    return () => { active = false; window.clearInterval(timer); window.removeEventListener('tlg-support-inbox-changed', refreshOfficial) }
  }, [user?.id])
  const inboxUnread = supportUnread + officialUnread
  const inboxBadge = inboxUnread > 99 ? '99+' : formatNumber(inboxUnread)
  const [settingsOpen, setSettingsOpen] = useState(false)
  const [currentRank, setCurrentRank] = useState<number | null>(null)
  const settingsRef = useRef<HTMLDivElement | null>(null)

  const displayName = player
    ? `${player.first_name} ${player.last_name}`.trim()
    : t('header.playerFallback')
  const countryName = getCountryName(player?.country_code, localeTag, t('header.countryNotSet'))

  useEffect(() => {
    let active = true

    async function loadCurrentRank() {
      if (!player?.id) {
        setCurrentRank(null)
        return
      }

      const { data, error } = await supabase.rpc('player_current_rank_position_v1', {
        p_player_id: player.id,
      })

      if (!active) return

      if (error || data === null || data === undefined) {
        setCurrentRank(null)
        return
      }

      const rank = Number(data)
      setCurrentRank(Number.isFinite(rank) && rank > 0 ? rank : null)
    }

    void loadCurrentRank()

    return () => {
      active = false
    }
  }, [player?.id])

  useEffect(() => {
    function handlePointerDown(event: MouseEvent) {
      if (!settingsRef.current?.contains(event.target as Node)) {
        setSettingsOpen(false)
      }
    }

    function handleKeyDown(event: KeyboardEvent) {
      if (event.key === 'Escape') setSettingsOpen(false)
    }

    document.addEventListener('mousedown', handlePointerDown)
    document.addEventListener('keydown', handleKeyDown)

    return () => {
      document.removeEventListener('mousedown', handlePointerDown)
      document.removeEventListener('keydown', handleKeyDown)
    }
  }, [])

  function openManagerPage(path: string) {
    setSettingsOpen(false)
    navigate(path)
  }

  async function handleLogout() {
    if (user?.is_anonymous) return
    setSettingsOpen(false)
    await signOut()
    navigate('/', { replace: true })
  }

  return (
    <header className="tlg-v2-header tlg-v4-header">
      <div className="tlg-v2-header-left tlg-v4-player-identity">
        <button
          type="button"
          className="tlg-v2-mobile-menu"
          onClick={onToggleSidebarMobile}
          aria-controls="tlg-game-sidebar"
          aria-expanded={mobileNavigationOpen}
          aria-label={t('header.openNavigation')}
        >
          <Menu size={18} />
        </button>

        {player && (
          <>
            <div className="tlg-v6-header-rank" data-tutorial-id="header-rank" aria-label={currentRank ? t('header.worldRankAria', { rank: formatNumber(currentRank) }) : t('header.worldRankUnavailable')}>
              {currentRank ? `#${formatNumber(currentRank)}` : '—'}
            </div>
            <span className="tlg-v6-header-identity-divider" aria-hidden="true" />
          </>
        )}

        <div className="min-w-0">
          <strong className="tlg-v4-player-name">{displayName}</strong>
          <span className="tlg-v4-player-country">
            <CountryFlag
              countryCode={player?.country_code}
              countryName={countryName}
              width={22}
              height={16}
            />
            <span>{countryName}</span>
          </span>
        </div>
      </div>

      <div className="tlg-v4-header-actions">
        <WinterPromotion />
        {user?.is_anonymous && (
          <button
            type="button"
            className="tlg-v4-header-action tlg-guest-register-action"
            aria-label="Register to save your guest player and progress"
            onClick={() => navigate('/guest/register')}
          >
            <UserPlus size={17} />
            <span className="tlg-guest-register-long">Register · Save Progress</span>
            <span className="tlg-guest-register-short" aria-hidden="true">Register</span>
            <small>{guestTrial.state === 'active' ? `${guestTrial.daysLeft}d left` : guestTrial.state === 'expired' ? 'Trial ended' : 'Guest Player'}</small>
          </button>
        )}

        <button
          type="button"
          className="tlg-v4-header-action tlg-v4-notification-button"
          data-tutorial-id="header-notifications"
          aria-label={unreadCount > 0 ? t('header.notificationsUnread', { count: unreadCount }) : t('header.notifications')}
          onClick={() => navigate('/game/notifications')}
        >
          <Bell size={16} />
          <span>{t('header.notifications')}</span>
          {unreadCount > 0 && (
            <span className="tlg-v4-notification-badge" aria-hidden="true">
              {unreadCount > 99 ? '99+' : unreadCount}
            </span>
          )}
        </button>

        {supportUnread > 0 && (
          <button type="button" className="tlg-v4-header-action tlg-v4-notification-button" aria-label={t('inbox.support.title') + ': ' + supportUnread} onClick={() => navigate('/game/inbox?support=1')}>
            <Mail size={16}/><span>{t('header.inbox')}</span>
            <span className="tlg-v4-notification-badge" aria-hidden="true">{supportUnread > 99 ? '99+' : supportUnread}</span>
          </button>
        )}

        {user?.id && voteAvailable && <TennisVotePreview key={user.id} accountId={user.id} guest={Boolean(user.is_anonymous)} autoOpen={openVote} />}

        {isPremium && (
          <button
            type="button"
            className="tlg-v4-header-action tlg-commerce-premium-tab"
            data-tutorial-id="header-premium"
            aria-label={t('header.premium')}
            onClick={() => navigate('/game/pro-packages')}
          >
            <Crown size={16} />
            <span>{t('header.premium')}</span>
          </button>
        )}

        <div className="tlg-v4-settings" ref={settingsRef}>
          <button
            type="button"
            className="tlg-v4-header-action"
            data-tutorial-id="header-settings"
            aria-haspopup="menu"
            aria-expanded={settingsOpen}
            onClick={() => setSettingsOpen((value) => !value)}
          >
            <Settings size={16} />
            <span>{t('header.settings')}</span>
            {inboxUnread > 0 && <span className="tlg-v4-notification-badge" style={{ backgroundColor: '#dc2626', color: '#fff' }} aria-label={t('header.inbox') + ': ' + inboxBadge}>{inboxBadge}</span>}
            {blogUnread > 0 && <span style={{color:'#dc2626',display:'inline-flex',gap:3,alignItems:'center'}} aria-label={'Blog: '+blogUnread}><BookOpen size={13}/>{blogUnread > 99 ? '99+' : blogUnread}</span>}
            <ChevronDown size={13} className={settingsOpen ? 'tlg-v4-chevron-open' : ''} />
          </button>

          {settingsOpen && (
            <div className="tlg-v4-settings-menu" role="menu">
              <div className="tlg-v4-settings-heading">{t('header.managerSettings')}</div>

              <button type="button" className="tlg-v4-settings-row" onClick={() => openManagerPage('/game/player-account')}>
                <span><strong>{t('header.playerAccount')}</strong><small>{t('header.playerAccountDesc')}</small></span>
              </button>

              <button type="button" className="tlg-v4-settings-row" onClick={() => openManagerPage('/game/preferences')}>
                <span><strong>{t('header.gamePreferences')}</strong><small>{t('header.gamePreferencesDesc')}</small></span>
              </button>

              <button type="button" className="tlg-v4-settings-row" onClick={() => openManagerPage('/game/inbox')}>
                <span><strong>{t('header.inbox')}</strong><small>{t('header.inboxDesc')}</small></span>
                {inboxUnread > 0 && <span className="tlg-v4-notification-badge" style={{ backgroundColor: '#dc2626', color: '#fff' }}>{inboxBadge}</span>}
              </button>

              <button type="button" className="tlg-v4-settings-row" onClick={() => openManagerPage('/game/help')}>
                <span><strong>{t('header.help')}</strong><small>{t('header.helpDesc')}</small></span>
              </button>

              <button type="button" className="tlg-v4-settings-row" onClick={() => openManagerPage('/game/blog')}>
                <span><strong>Blog</strong><small>{t('blog.description', { defaultValue: 'Game updates and release history' })}</small></span>
                {blogUnread > 0 && <span className="tlg-v4-notification-badge" style={{ backgroundColor: '#dc2626', color: '#fff' }}>{blogUnread > 99 ? '99+' : blogUnread}</span>}
              </button>

              <button type="button" className="tlg-v4-settings-row" onClick={() => openManagerPage('/game/forum')}>
                <span><strong>{t('header.forum')}</strong><small>{t('header.forumDesc')}</small></span>
              </button>

              <button type="button" className="tlg-v4-settings-row" onClick={() => openManagerPage('/game/pro-packages')}>
                <span><strong>{t('header.proPackages')}</strong><small>{t('header.proPackagesDesc')}</small></span>
              </button>

              <button type="button" className="tlg-v4-settings-row" onClick={() => openManagerPage('/game/contact')}>
                <span><strong>{t('header.contactUs')}</strong><small>{t('header.contactUsDesc')}</small></span>
              </button>

              <button type="button" className="tlg-v4-settings-row" onClick={() => openManagerPage('/game/invite-friends')}>
                <span><strong>{t('header.inviteFriends')}</strong><small>{t('header.inviteFriendsDesc')}</small></span>
              </button>

              <button type="button" className="tlg-v4-settings-row" onClick={handleLogout} disabled={user?.is_anonymous === true} title={user?.is_anonymous ? "Close your browser instead, or register to keep your guest player." : undefined} style={user?.is_anonymous ? { opacity: 0.5, cursor: "not-allowed" } : undefined}>
                <span><strong>{t('header.logout')}</strong><small>{user?.is_anonymous ? 'Disabled during guest trial. Register to enable logout.' : t('header.logoutDesc')}</small></span>
              </button>
            </div>
          )}
        </div>
      </div>
    </header>
  )
}


function WinterPromotion() {
  const navigate = useNavigate()
  const { i18n } = useTranslation()
  const [active, setActive] = useState(false)
  const [open, setOpen] = useState(false)
  const dialog = useRef<HTMLDialogElement>(null)
  const language = i18n.language.split('-')[0]
  const labels: Record<string, [string,string,string]> = {
    en: ['Christmas offers', 'Explore Christmas offers', 'Close'],
    de: ['Weihnachtsangebote', 'Weihnachtsangebote entdecken', 'Schließen'],
    fr: ['Offres de Noël', 'Découvrir les offres de Noël', 'Fermer'],
    es: ['Ofertas de Navidad', 'Ver ofertas de Navidad', 'Cerrar'],
    it: ['Offerte di Natale', 'Scopri le offerte di Natale', 'Chiudi'],
    pt: ['Ofertas de Natal', 'Descobrir ofertas de Natal', 'Fechar'],
    ru: ['Новогодние предложения', 'Посмотреть предложения', 'Закрыть'],
    sr: ['Praznične ponude', 'Pogledaj praznične ponude', 'Zatvori'],
    hr: ['Božićne ponude', 'Pogledaj božićne ponude', 'Zatvori'],
  }
  const [title, explore, close] = labels[language] ?? labels.en
  useEffect(() => {
    let alive = true
    let busy = false
    async function refresh() {
      if (busy || document.visibilityState !== 'visible') return
      busy = true
      try {
        const { data, error } = await supabase.rpc('get_winter_promotion_v1', { p_claim_popup: true })
        if (!alive) return
        if (error || !data?.active) { setActive(false); setOpen(false); return }
        setActive(true)
        if (data.show_popup) setOpen(true)
      } catch {
        if (alive) { setActive(false); setOpen(false) }
      } finally { busy = false }
    }
    void refresh()
    const timer = window.setInterval(() => void refresh(), 60000)
    const onVisible = () => { void refresh() }
    document.addEventListener('visibilitychange', onVisible)
    return () => { alive = false; window.clearInterval(timer); document.removeEventListener('visibilitychange', onVisible) }
  }, [])
  useEffect(() => {
    const node = dialog.current
    if (open && node && !node.open) node.showModal()
    if (!open && node?.open) node.close()
  }, [open, active])
  const goToShop = () => { setOpen(false); navigate('/game/pro-packages') }
  if (!active) return null
  return <>
    <button type="button" onClick={goToShop} title={title} aria-label={title} style={{border:0,background:'transparent',padding:0,cursor:'pointer',flexShrink:0}}>
      <img src="https://okuravitxocyevkexfgi.supabase.co/storage/v1/object/public/Admin%20Staff/Others/Tennis%20Legacy%20dashboard%20icon.png" alt={title} style={{width:56,height:56,objectFit:'contain',display:'block'}} />
    </button>
    <dialog ref={dialog} aria-label={title} onCancel={() => setOpen(false)} onClose={() => setOpen(false)}
      style={{width:'min(94vw,1100px)',maxWidth:'94vw',maxHeight:'94dvh',padding:16,border:0,borderRadius:12,background:'#fff',color:'#111',overflow:'auto'}}>
      <div style={{display:'flex',justifyContent:'space-between',alignItems:'center',marginBottom:8}}>
        <strong>{title}</strong>
        <button type="button" aria-label={close} onClick={() => setOpen(false)} style={{fontSize:24,padding:'4px 12px'}}>×</button>
      </div>
      <img src="https://okuravitxocyevkexfgi.supabase.co/storage/v1/object/public/Admin%20Staff/Others/Tennis%20Legacy%20main%20promotion.png" alt={title} style={{display:'block',width:'100%',maxHeight:'70dvh',objectFit:'contain'}} />
      <button type="button" onClick={goToShop} style={{display:'block',margin:'12px auto 0',padding:'12px 24px',border:0,borderRadius:8,fontWeight:700,background:'#123b82',color:'#fff',cursor:'pointer'}}>{explore}</button>
    </dialog>
  </>
}
