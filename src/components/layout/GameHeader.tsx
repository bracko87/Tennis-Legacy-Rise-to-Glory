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
  const [forumUnread,setForumUnread]=useState(0)
 useEffect(()=>{
 let active=true;setForumUnread(0)
 if(!user?.id || user.is_anonymous)return
 async function refresh(){try{const {data,error}=await supabase.rpc('tl_forum_unread_count_v1');if(active && !error)setForumUnread(Number(data)||0)}catch{}}
 void refresh()
 const timer=window.setInterval(refresh,30000)
 window.addEventListener('tl-forum-read',refresh)
 return()=>{active=false;window.clearInterval(timer);window.removeEventListener('tl-forum-read',refresh)}
 },[user?.id,user?.is_anonymous])
 const [blogUnread, setBlogUnread] = useState(0)
  useEffect(() => {
    let active = true
    setBlogUnread(0)
    if (!user?.id) return
    async function refreshBlog() {
      try {
        const { data, error } = await supabase.rpc('tl_blog_notification_count_v2')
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
            {inboxUnread > 0 && <span className="tlg-v4-notification-badge" style={{ flex: '0 0 auto', width: 'auto', minWidth: 18, height: 18, padding: '0 4px', boxSizing: 'border-box', display: 'inline-flex', alignItems: 'center', justifyContent: 'center', borderRadius: 999, fontSize: 10, lineHeight: 1,  backgroundColor: '#dc2626', color: '#fff' }} aria-label={t('header.inbox') + ': ' + inboxBadge}>{inboxBadge}</span>}
            {forumUnread > 0 && <span className="tlg-v4-notification-badge" style={{ flex: '0 0 auto', width: 'auto', minWidth: 18, height: 18, padding: '0 4px', boxSizing: 'border-box', display: 'inline-flex', alignItems: 'center', justifyContent: 'center', borderRadius: 999, fontSize: 10, lineHeight: 1, backgroundColor:'#1675c1',color:'#fff'}} aria-label={'Forum: '+forumUnread}>{forumUnread > 99 ? '99+' : forumUnread}</span>}
             {blogUnread > 0 && <span className="tlg-v4-notification-badge" style={{ flex: '0 0 auto', width: 'auto', minWidth: 18, height: 18, padding: '0 4px', boxSizing: 'border-box', display: 'inline-flex', alignItems: 'center', justifyContent: 'center', borderRadius: 999, fontSize: 10, lineHeight: 1, backgroundColor:'#dc2626',color:'#fff'}} aria-label={'Blog: '+blogUnread}>{blogUnread > 99 ? '99+' : blogUnread}</span>}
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
                {inboxUnread > 0 && <span className="tlg-v4-notification-badge" style={{ flex: '0 0 auto', width: 'auto', minWidth: 18, height: 18, padding: '0 4px', boxSizing: 'border-box', display: 'inline-flex', alignItems: 'center', justifyContent: 'center', borderRadius: 999, fontSize: 10, lineHeight: 1,  backgroundColor: '#dc2626', color: '#fff' }}>{inboxBadge}</span>}
              </button>

              <button type="button" className="tlg-v4-settings-row" onClick={() => openManagerPage('/game/help')}>
                <span><strong>{t('header.help')}</strong><small>{t('header.helpDesc')}</small></span>
              </button>

              <button type="button" className="tlg-v4-settings-row" onClick={() => openManagerPage('/game/blog')}>
                <span><strong>Blog</strong><small>{t('blog.description', { defaultValue: 'Game updates and release history' })}</small></span>
                {blogUnread > 0 && <span className="tlg-v4-notification-badge" style={{ flex: '0 0 auto', width: 'auto', minWidth: 18, height: 18, padding: '0 4px', boxSizing: 'border-box', display: 'inline-flex', alignItems: 'center', justifyContent: 'center', borderRadius: 999, fontSize: 10, lineHeight: 1,  backgroundColor: '#dc2626', color: '#fff' }}>{blogUnread > 99 ? '99+' : blogUnread}</span>}
              </button>

              <button type="button" className="tlg-v4-settings-row" onClick={() => openManagerPage('/game/forum')}>
                <span><strong>{t('header.forum')}</strong><small>Community discussions</small></span>{forumUnread > 0 && <span className="tlg-v4-notification-badge" style={{ flex: '0 0 auto', width: 'auto', minWidth: 18, height: 18, padding: '0 4px', boxSizing: 'border-box', display: 'inline-flex', alignItems: 'center', justifyContent: 'center', borderRadius: 999, fontSize: 10, lineHeight: 1, backgroundColor:'#1675c1',color:'#fff'}}>{forumUnread > 99 ? '99+' : forumUnread}</span>}
              </button>

              <button type="button" className="tlg-v4-settings-row" onClick={() => openManagerPage('/game/discord')}>
                <span><strong>Discord</strong><small>Join our Discord community</small></span>
              </button>

              <button type="button" className="tlg-v4-settings-row" onClick={() => openManagerPage('/game/pro-packages')}>
                <span><strong>{t('header.proPackages')}</strong><small>{t('header.proPackagesDesc')}</small></span>
              </button>

              <button type="button" className="tlg-v4-settings-row" onClick={() => openManagerPage('/game/roadmap')}><span><strong>Roadmap</strong><small>Development plans and progress</small></span></button>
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
