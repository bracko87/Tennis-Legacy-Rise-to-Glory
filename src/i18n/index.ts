import i18n from 'i18next'
import { initReactI18next } from 'react-i18next'

import en from './locales/en'
import sr from './locales/sr'
import de from './locales/de'
import es from './locales/es'
import it from './locales/it'
import fr from './locales/fr'
import ru from './locales/ru'
import pt from './locales/pt'

export const SUPPORTED_LOCALES = ['en', 'sr', 'de', 'es', 'it', 'fr', 'ru', 'pt'] as const
export type AppLocale = typeof SUPPORTED_LOCALES[number]

export const ENABLED_LOCALES: readonly AppLocale[] = [...SUPPORTED_LOCALES]

export const LOCALE_TAGS: Record<AppLocale, string> = {
  en: 'en-US',
  sr: 'sr-Latn-RS',
  de: 'de-DE',
  es: 'es-ES',
  it: 'it-IT',
  fr: 'fr-FR',
  ru: 'ru-RU',
  pt: 'pt-BR',
}

export function normalizeAppLocale(value?: string | null): AppLocale {
  const normalized = (value || 'en').trim().toLowerCase().split('-')[0]
  return (SUPPORTED_LOCALES as readonly string[]).includes(normalized)
    ? normalized as AppLocale
    : 'en'
}

// Market filter copy for every supported language.
const equipmentMarketSponsorFilter = {
  en: {"only":"Sponsored equipment only","label":"Sponsored","empty":"No equipment in this category is covered by your active technical sponsors."},
  sr: {"only":"Samo sponzorisana oprema","label":"Sponzorisano","empty":"Nema opreme u ovoj kategoriji koju pokrivaju tvoji aktivni tehnički sponzori."},
  de: {"only":"Nur gesponserte Ausrüstung","label":"Gesponsert","empty":"Deine aktiven technischen Sponsoren decken keine Ausrüstung in dieser Kategorie ab."},
  es: {"only":"Solo equipamiento patrocinado","label":"Patrocinado","empty":"Tus patrocinadores técnicos activos no cubren equipamiento de esta categoría."},
  it: {"only":"Solo attrezzatura sponsorizzata","label":"Sponsorizzata","empty":"I tuoi sponsor tecnici attivi non coprono attrezzatura di questa categoria."},
  fr: {"only":"Équipement sponsorisé uniquement","label":"Sponsorisé","empty":"Tes sponsors techniques actifs ne couvrent aucun équipement de cette catégorie."},
  ru: {"only":"Только спонсорская экипировка","label":"Спонсорская","empty":"Активные технические спонсоры не покрывают экипировку в этой категории."},
  pt: {"only":"Apenas equipamentos patrocinados","label":"Patrocinado","empty":"Seus patrocinadores técnicos ativos não cobrem equipamentos desta categoria."},
} as const

void i18n
  .use(initReactI18next)
  .init({
    resources: {
      en: { translation: { ...en, equipmentMarketSponsorFilter: equipmentMarketSponsorFilter.en } },
      sr: { translation: { ...sr, equipmentMarketSponsorFilter: equipmentMarketSponsorFilter.sr } },
      de: { translation: { ...de, equipmentMarketSponsorFilter: equipmentMarketSponsorFilter.de } },
      es: { translation: { ...es, equipmentMarketSponsorFilter: equipmentMarketSponsorFilter.es } },
      it: { translation: { ...it, equipmentMarketSponsorFilter: equipmentMarketSponsorFilter.it } },
      fr: { translation: { ...fr, equipmentMarketSponsorFilter: equipmentMarketSponsorFilter.fr } },
      ru: { translation: { ...ru, equipmentMarketSponsorFilter: equipmentMarketSponsorFilter.ru } },
      pt: { translation: { ...pt, equipmentMarketSponsorFilter: equipmentMarketSponsorFilter.pt } },
    },
    lng: normalizeAppLocale(
      typeof window !== 'undefined'
        ? window.localStorage.getItem('tlg:locale') || 'en'
        : 'en',
    ),
    fallbackLng: 'en',
    supportedLngs: [...SUPPORTED_LOCALES],
    nonExplicitSupportedLngs: true,
    load: 'languageOnly',
    returnNull: false,
    interpolation: { escapeValue: false },
  })

export default i18n
