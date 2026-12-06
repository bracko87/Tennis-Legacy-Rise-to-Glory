import { useTranslation } from 'react-i18next'
import { TENNIS_FACEBOOK_URL } from '../../lib/communityLinks'

export const facebookLabels: Record<string, string> = {
  "en": "Follow us on Facebook",
  "de": "Folge uns auf Facebook",
  "sr": "Prati nas na Facebooku",
  "es": "Síguenos en Facebook",
  "it": "Seguici su Facebook",
  "fr": "Suivez-nous sur Facebook",
  "ru": "Следите за нами в Facebook",
  "pt": "Siga-nos no Facebook"
}

export default function FacebookLink({ className, compact = false }: { className?: string; compact?: boolean }) {
  const { i18n } = useTranslation()
  const label = facebookLabels[(i18n.resolvedLanguage || 'en').split('-')[0]] || facebookLabels.en
  return <a className={className} href={TENNIS_FACEBOOK_URL} target="_blank" rel="noopener noreferrer" aria-label={label} title={label} style={{ display: 'inline-flex', alignItems: 'center', justifyContent: 'center', gap: 6, maxWidth: '100%', fontSize: compact ? 11 : undefined }}><svg width="17" height="17" viewBox="0 0 24 24" fill="currentColor" aria-hidden="true" style={{flexShrink:0}}><path d="M22 12a10 10 0 1 0-11.56 9.88v-6.99H7.9V12h2.54V9.8c0-2.51 1.49-3.9 3.78-3.9 1.1 0 2.24.2 2.24.2v2.46H15.2c-1.24 0-1.63.77-1.63 1.56V12h2.77l-.44 2.89h-2.33v6.99A10 10 0 0 0 22 12Z"/></svg>{compact ? 'Facebook' : label}</a>
}
