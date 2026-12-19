import { ArrowLeft, Mail, Send, UserRound } from 'lucide-react'
import { useCallback, useEffect, useMemo, useState } from 'react'
import { useTranslation } from 'react-i18next'
import { Link, useSearchParams } from 'react-router'

import GameLayout from '../../components/layout/GameLayout'
import usePlayerAvatarUrl from '../../hooks/usePlayerAvatarUrl'
import { useLocalization } from '../../i18n/LocalizationProvider'
import { supabase } from '../../lib/supabase'
import '../../styles/player-inbox.css'

interface OfficialMessage {
  id: string
  sender_label: string
  subject: string
  body: string
  created_at: string
  read_at: string | null
}

interface SupportMessage {
  delivery_id: string
  page_label: string
  message: string
  sent_at: string
  read_at: string | null
  response: 'fixed' | 'persists' | null
  response_body: string | null
  responded_at: string | null
  can_respond: boolean
}

function SupportResolution({ item, reload }: { item: SupportMessage; reload: () => Promise<void> }) {
  const { t } = useTranslation()
  const { formatRealDate } = useLocalization()
  const [expanded, setExpanded] = useState(false)
  const [draft, setDraft] = useState('')
  const [busy, setBusy] = useState(false)
  const [error, setError] = useState<string | null>(null)
  const [submitted, setSubmitted] = useState<'fixed' | 'persists' | null>(null)
  async function respond(response: 'fixed' | 'persists') {
    if (busy || submitted || item.response || !item.can_respond || (response === 'persists' && !draft.trim())) return
    setBusy(true); setError(null)
    try {
      const { error: rpcError } = await supabase.rpc('inbox_respond_bug_resolution_v1', {
        p_delivery_id: item.delivery_id, p_response: response, p_body: response === 'persists' ? draft.trim() : null,
      })
      if (rpcError) throw rpcError
      setSubmitted(response)
      await reload()
      window.dispatchEvent(new Event('tlg-support-inbox-changed'))
    } catch (err) {
      setError((err as { message?: string })?.message || t('inbox.support.failed'))
    } finally { setBusy(false) }
  }
  const response = item.response || submitted
  return (
    <article className="tlg-support-message">
      <strong>{t('inbox.support.subject', { page: item.page_label })}</strong>
      <small>{formatRealDate(item.sent_at, { dateStyle: 'short', timeStyle: 'short' })}</small>
      <p className="tlg-support-body">{item.message}</p>
      {response ? (
        <div role="status" className="tlg-support-feedback">
          <strong>{t(response === 'fixed' ? 'inbox.support.confirmed' : 'inbox.support.reopened')}</strong>
          {response === 'persists' && (item.response_body || draft) ? <p className="tlg-support-body">{item.response_body || draft}</p> : null}
        </div>
      ) : !item.can_respond ? <p>{t('inbox.support.unavailable')}</p> : (
        <div className="tlg-support-feedback">
          <strong>{t('inbox.support.question')}</strong>
          <div className="tlg-support-actions">
            <button type="button" disabled={busy || expanded} onClick={() => void respond('fixed')}>{t('inbox.support.fixed')}</button>
            <button type="button" disabled={busy} onClick={() => setExpanded(!expanded)}>{t('inbox.support.persists')}</button>
          </div>
          {expanded && <>
            <textarea aria-label={t('inbox.support.describe')} placeholder={t('inbox.support.describe')} value={draft} onChange={event => setDraft(event.target.value)} rows={4} maxLength={4000} disabled={busy}/>
            <div className="tlg-support-actions"><button type="button" disabled={busy || !draft.trim()} onClick={() => void respond('persists')}>{busy ? t('inbox.sending') : t('inbox.support.send')}</button></div>
          </>}
        </div>
      )}
      {error && <p role="alert" className="tlg-inbox-error">{error}</p>}
    </article>
  )
}

interface InboxConversation {
  conversation_id: string
  other_player_id: string
  other_first_name: string
  other_last_name: string
  other_world: 'ATP' | 'WTA'
  other_country_code: string
  other_image_path: string | null
  last_message: string | null
  last_message_at: string | null
  unread_count: number
}

interface ConversationMessage {
  message_id: string
  sender_player_id: string
  body: string
  created_at: string
  is_mine: boolean
}

function ConversationAvatar({ path, name, alt }: { path: string | null; name: string; alt: string }) {
  const avatarUrl = usePlayerAvatarUrl(path)
  return <span className="tlg-inbox-avatar">{avatarUrl ? <img src={avatarUrl} alt={alt} /> : <UserRound size={22} />}</span>
}

export default function InboxPage() {
  const { t } = useTranslation()
  const { formatRealDate } = useLocalization()
  const [searchParams, setSearchParams] = useSearchParams()
  const supportSelected = searchParams.get('support') === '1'
  const officialSelected = searchParams.get('official') === '1'
  const selectedId = supportSelected || officialSelected ? null : searchParams.get('conversation')
  const [officialMessages, setOfficialMessages] = useState<OfficialMessage[]>([])
  const [officialError, setOfficialError] = useState<string | null>(null)
  const [officialLoading, setOfficialLoading] = useState(true)
  const officialUnread = officialMessages.filter(item => !item.read_at).length
  useEffect(() => {
    let cancelled = false
    async function loadOfficial() {
      const { data, error } = await supabase.from('official_inbox_messages')
        .select('id,sender_label,subject,body,created_at,read_at')
        .order('created_at', { ascending: false })
      if (cancelled) return
      setOfficialLoading(false)
      if (error) { setOfficialError(error.message); return }
      const items = (data ?? []) as OfficialMessage[]
      setOfficialError(null)
      setOfficialMessages(items)
      if (officialSelected) {
        const ids = items.filter(item => !item.read_at).map(item => item.id)
        if (ids.length) {
          const readAt = new Date().toISOString()
          const { error: readError } = await supabase.from('official_inbox_messages')
            .update({ read_at: readAt }).in('id', ids).is('read_at', null)
          if (cancelled) return
          if (readError) { setOfficialError(readError.message); return }
          setOfficialMessages(current => current.map(item => ids.includes(item.id) ? { ...item, read_at: readAt } : item))
          window.dispatchEvent(new Event('tlg-support-inbox-changed'))
        }
      }
    }
    void loadOfficial()
    const timer = window.setInterval(() => void loadOfficial(), 10000)
    return () => { cancelled = true; window.clearInterval(timer) }
  }, [officialSelected])
  const [supportMessages, setSupportMessages] = useState<SupportMessage[]>([])
  const [supportError, setSupportError] = useState<string | null>(null)
  const [supportLoading, setSupportLoading] = useState(true)
  const supportUnread = supportMessages.filter(item => !item.read_at).length
  const loadSupport = useCallback(async () => {
    const { data, error: rpcError } = await supabase.rpc('get_bug_support_inbox_v1')
    if (rpcError) { setSupportError(rpcError.message); setSupportLoading(false); return }
    const items = (data ?? []) as SupportMessage[]
    setSupportMessages(items)
    setSupportError(null)
    setSupportLoading(false)
    if (supportSelected) {
      const unread = items.filter(item => !item.read_at)
      if (unread.length) {
        const results = await Promise.all(unread.map(item => supabase.rpc('mark_bug_support_read_v1', { p_delivery_id: item.delivery_id })))
        const readIds = new Set(unread.filter((_, i) => !results[i].error).map(item => item.delivery_id))
        setSupportMessages(current => current.map(item => readIds.has(item.delivery_id) ? { ...item, read_at: item.read_at || new Date().toISOString() } : item))
        window.dispatchEvent(new Event('tlg-support-inbox-changed'))
      }
    }
  }, [supportSelected])
  useEffect(() => {
    void loadSupport()
    const timer = window.setInterval(() => void loadSupport(), 10000)
    return () => window.clearInterval(timer)
  }, [loadSupport])
  const [conversations, setConversations] = useState<InboxConversation[]>([])
  const [messages, setMessages] = useState<ConversationMessage[]>([])
  const [loadingInbox, setLoadingInbox] = useState(true)
  const [loadingMessages, setLoadingMessages] = useState(false)
  const [draft, setDraft] = useState('')
  const [sending, setSending] = useState(false)
  const [error, setError] = useState<string | null>(null)

  const activeConversation = useMemo(
    () => conversations.find((conversation) => conversation.conversation_id === selectedId) ?? null,
    [conversations, selectedId],
  )

  const loadInbox = useCallback(async () => {
    const { data, error: inboxError } = await supabase.rpc('get_player_inbox_v1')
    if (inboxError) {
      setError(inboxError.message)
      setConversations([])
    } else {
      setConversations((data ?? []) as InboxConversation[])
    }
    setLoadingInbox(false)
  }, [])

  const loadMessages = useCallback(async (conversationId: string, quiet = false) => {
    if (!quiet) setLoadingMessages(true)
    const { data, error: messageError } = await supabase.rpc('get_player_conversation_messages_v1', {
      p_conversation_id: conversationId,
    })
    if (messageError) {
      setError(messageError.message)
      setMessages([])
    } else {
      setMessages((data ?? []) as ConversationMessage[])
      setError(null)
    }
    if (!quiet) setLoadingMessages(false)
  }, [])

  useEffect(() => { void loadInbox() }, [loadInbox])

  useEffect(() => {
    if (!selectedId) {
      setMessages([])
      return
    }
    void loadMessages(selectedId)
    void loadInbox()
    const timer = window.setInterval(() => {
      void loadMessages(selectedId, true)
      void loadInbox()
    }, 5000)
    return () => window.clearInterval(timer)
  }, [selectedId, loadInbox, loadMessages])

  async function sendMessage(event: React.FormEvent<HTMLFormElement>) {
    event.preventDefault()
    if (!selectedId || !draft.trim() || sending) return
    setSending(true)
    setError(null)
    const { error: sendError } = await supabase.rpc('send_player_message_v1', {
      p_conversation_id: selectedId,
      p_body: draft.trim(),
    })
    if (sendError) {
      setError(sendError.message)
    } else {
      setDraft('')
      await Promise.all([loadMessages(selectedId), loadInbox()])
    }
    setSending(false)
  }

  function selectConversation(id: string) {
    setSearchParams({ conversation: id })
  }

  return (
    <GameLayout title={t('inbox.title')} subtitle={t('inbox.subtitle')}>
      <div className="tlg-inbox-page">
        <header className="tlg-inbox-heading">
          <div>
            <span>{t('inbox.eyebrow')}</span>
            <h2>{t('inbox.title')}</h2>
            <p>{t('inbox.intro')}</p>
          </div>
          <Mail size={22} />
        </header>

        <div className="tlg-inbox-layout">
          <aside className={`tlg-inbox-sidebar ${selectedId || supportSelected || officialSelected ? 'tlg-inbox-sidebar-mobile-hidden' : ''}`}>
            <div className="tlg-inbox-sidebar-head"><strong>{t('inbox.conversations')}</strong><span>{conversations.length}</span></div>
            <button type="button" className={`tlg-inbox-conversation ${supportSelected ? 'tlg-inbox-conversation-active' : ''}`} onClick={() => setSearchParams({ support: '1' })}>
              <span className="tlg-inbox-avatar"><Mail size={22}/></span>
              <span className="tlg-inbox-conversation-copy"><strong>{t('inbox.support.title')}</strong><small>{t('inbox.support.subtitle')}</small></span>
              {supportUnread > 0 && <span className="tlg-inbox-unread">{supportUnread}</span>}
            </button>
            {(officialMessages.length > 0 || officialSelected) && <button type="button" className={`tlg-inbox-conversation ${officialSelected ? 'tlg-inbox-conversation-active' : ''}`} onClick={() => setSearchParams({ official: '1' })}>
              <span className="tlg-inbox-avatar"><Mail size={22}/></span>
              <span className="tlg-inbox-conversation-copy"><strong>Next Quest Studio</strong><small>{officialMessages[0]?.subject}</small></span>
              {officialUnread > 0 && <span className="tlg-inbox-unread">{officialUnread}</span>}
            </button>}
            {loadingInbox ? (
              <div className="tlg-inbox-empty">{t('inbox.loadingConversations')}</div>
            ) : conversations.length === 0 ? (
              <div className="tlg-inbox-empty"><Mail size={24} /><strong>{t('inbox.noConversations')}</strong><p>{t('inbox.noConversationsBody')}</p><Link to="/game/rankings">{t('inbox.openRankings')}</Link></div>
            ) : (
              <div className="tlg-inbox-conversation-list">
                {conversations.map((conversation) => {
                  const name = `${conversation.other_first_name} ${conversation.other_last_name}`
                  return (
                    <button key={conversation.conversation_id} type="button" className={`tlg-inbox-conversation ${selectedId === conversation.conversation_id ? 'tlg-inbox-conversation-active' : ''}`} onClick={() => selectConversation(conversation.conversation_id)}>
                      <ConversationAvatar path={conversation.other_image_path} name={name} alt={t('inbox.avatarAlt', { name })} />
                      <span className="tlg-inbox-conversation-copy"><strong>{name}</strong><small>{conversation.other_world} · {conversation.other_country_code}</small><p>{conversation.last_message || t('inbox.firstMessage')}</p></span>
                      {Number(conversation.unread_count) > 0 && <span className="tlg-inbox-unread">{conversation.unread_count}</span>}
                    </button>
                  )
                })}
              </div>
            )}
          </aside>

          <section className={`tlg-inbox-thread ${!selectedId && !supportSelected && !officialSelected ? 'tlg-inbox-thread-mobile-hidden' : ''}`}>
            {officialSelected ? (
              <>
                <header className="tlg-inbox-thread-head">
                  <button type="button" className="tlg-inbox-mobile-back" onClick={() => setSearchParams({})}><ArrowLeft size={16}/></button>
                  <span className="tlg-inbox-avatar"><Mail size={22}/></span>
                  <div><strong>Next Quest Studio</strong></div>
                </header>
                <div className="tlg-inbox-messages">
                  {officialError ? <p role="alert" className="tlg-inbox-error">{officialError}</p> : officialLoading ? <p>{t('inbox.loadingMessages')}</p> : officialMessages.map(item => (
                    <article key={item.id} className="tlg-support-message">
                      <strong>{item.subject}</strong>
                      <small>{item.sender_label} · {formatRealDate(item.created_at, { dateStyle: 'short', timeStyle: 'short' })}</small>
                      <p className="tlg-support-body" style={{ whiteSpace: 'pre-wrap' }}>{item.body}</p>
                    </article>
                  ))}
                </div>
              </>
            ) : supportSelected ? (
              <>
                <header className="tlg-inbox-thread-head">
                  <button type="button" className="tlg-inbox-mobile-back" onClick={() => setSearchParams({})}><ArrowLeft size={16}/></button>
                  <span className="tlg-inbox-avatar"><Mail size={22}/></span>
                  <div><strong>{t('inbox.support.title')}</strong><span>{t('inbox.support.subtitle')}</span></div>
                </header>
                <div className="tlg-inbox-messages">
                  {supportError ? <p className="tlg-inbox-error" role="alert">{supportError}</p> : supportLoading ? <p>{t('inbox.loadingMessages')}</p> : !supportMessages.length ? <div className="tlg-inbox-thread-empty">{t('inbox.support.empty')}</div> : supportMessages.map(item => <SupportResolution key={item.delivery_id} item={item} reload={loadSupport}/>)}
                </div>
              </>
            ) : !selectedId ? (
              <div className="tlg-inbox-thread-empty"><Mail size={30} /><strong>{t('inbox.selectConversation')}</strong><p>{t('inbox.historyHere')}</p></div>
            ) : (
              <>
                <header className="tlg-inbox-thread-head">
                  <button type="button" className="tlg-inbox-mobile-back" onClick={() => setSearchParams({})}><ArrowLeft size={16} /></button>
                  {activeConversation && <ConversationAvatar path={activeConversation.other_image_path} name={`${activeConversation.other_first_name} ${activeConversation.other_last_name}`} alt={t('inbox.avatarAlt', { name: `${activeConversation.other_first_name} ${activeConversation.other_last_name}` })} />}
                  <div>
                    <strong>{activeConversation ? `${activeConversation.other_first_name} ${activeConversation.other_last_name}` : t('inbox.conversation')}</strong>
                    {activeConversation && <span>{t('inbox.singles', { world: activeConversation.other_world, country: activeConversation.other_country_code })}</span>}
                  </div>
                  {activeConversation && <Link to={`/game/players/${activeConversation.other_player_id}`}>{t('inbox.viewProfile')}</Link>}
                </header>

                <div className="tlg-inbox-messages">
                  {loadingMessages ? <div className="tlg-inbox-thread-empty">{t('inbox.loadingMessages')}</div> : messages.length === 0 ? (
                    <div className="tlg-inbox-thread-empty"><strong>{t('inbox.startConversation')}</strong><p>{t('inbox.startBody')}</p></div>
                  ) : messages.map((message) => (
                    <div key={message.message_id} className={`tlg-inbox-message ${message.is_mine ? 'tlg-inbox-message-mine' : ''}`}>
                      <p>{message.body}</p>
                      <span>{formatRealDate(message.created_at, { dateStyle: 'short', timeStyle: 'short' })}</span>
                    </div>
                  ))}
                </div>

                <form className="tlg-inbox-compose" onSubmit={sendMessage}>
                  <textarea value={draft} onChange={(event) => setDraft(event.target.value)} placeholder={t('inbox.placeholder')} maxLength={2000} rows={3} />
                  <div><span>{draft.length}/2000</span><button type="submit" disabled={!draft.trim() || sending}><Send size={16} /> {sending ? t('inbox.sending') : t('inbox.send')}</button></div>
                </form>
              </>
            )}
          </section>
        </div>
        {error && <p className="tlg-inbox-error">{error}</p>}
      </div>
    </GameLayout>
  )
}
