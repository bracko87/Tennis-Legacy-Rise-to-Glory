import FacebookLink from '../layout/FacebookLink'
import { useEffect, useState } from 'react'
import { Link, useParams } from 'react-router'
import { ArrowLeft, ArrowRight, ChevronDown, MessageCircle } from 'lucide-react'
import { useLocalization } from '../../i18n/LocalizationProvider'
import MarketingHeader from '../layout/MarketingHeader'
import MarketingFooter from '../layout/MarketingFooter'
import en from './why-tennis/en'
import de from './why-tennis/de'
import sr from './why-tennis/sr'
import es from './why-tennis/es'
import fr from './why-tennis/fr'
import it from './why-tennis/it'
import pt from './why-tennis/pt'
import ru from './why-tennis/ru'
import '../../styles/home-why-tennis.css'

const DISCORD_INVITE = 'https://discord.gg/RBBtXgZey2'
export const TENNIS_FEATURES = [
  [
    "live-match-coaching",
    "Live match coaching",
    "Change tactics as the match unfolds.",
    "Watch eligible singles matches point by point and submit new tactical commands for the next game when the coaching window opens.",
    [
      "matches",
      "tournament-preparation"
    ]
  ],
  [
    "career",
    "Create your tennis legacy",
    "Build your own pro career.",
    "Choose ATP or WTA, nationality, home city, handedness, preferred surface and playing style. Your identity is the foundation of a long-term career.",
    [
      "creating-a-career",
      "player-profile-account"
    ]
  ],
  [
    "property-relocation",
    "Property & relocation",
    "Buy a home and change your career base.",
    "Eligible Premium players can purchase qualifying properties and establish a new home base, including in another country.",
    [
      "private-life"
    ]
  ],
  [
    "private-jet-travel",
    "Private jets & tournament travel",
    "Fly to events in your own aircraft.",
    "Eligible Premium players can use an owned, travel-capable private jet for tournament journeys when its range and seating permit.",
    [
      "private-life",
      "schedule-travel"
    ]
  ],
  [
    "calendar",
    "597 tournaments in Season 1",
    "Explore a worldwide tournament calendar.",
    "Review the tournament calendar for event dates, categories and surfaces. Applications are processed according to eligibility, ranking and available draw places.",
    [
      "calendar",
      "tournament-selection"
    ]
  ],
  [
    "tactics",
    "Match tactics & preparation",
    "Adapt tactics to opponents.",
    "Set tournament default tactics or an individual match override. Options include serve placement, return position, rally length, court position, targeting and risk.",
    [
      "tournament-preparation",
      "matches"
    ]
  ],
  [
    "skills",
    "Player skills & development",
    "Develop your playing style.",
    "Improve serving, returning, movement and other abilities through development. Handedness affects match geometry rather than providing automatic skill bonuses.",
    [
      "skills"
    ]
  ],
  [
    "training",
    "Weekly training",
    "Train, improve and recover.",
    "Set regular training priorities and follow development gains and condition changes. Training runs on medically cleared home days.",
    [
      "regular-training"
    ]
  ],
  [
    "training-camps",
    "Training camps",
    "Focus on player development.",
    "Book a paid camp at a location and select travel, accommodation and participating staff. Camps provide stronger development than ordinary training, with diminishing returns over longer periods.",
    [
      "training-camps"
    ]
  ],
  [
    "staff",
    "Staff & contracts",
    "Build your support team.",
    "Explore the staff market, compare roles, quality and salary, and negotiate contract length and pay. Active contracts create ongoing financial commitments.",
    [
      "staff"
    ]
  ],
  [
    "travel",
    "Travel & scheduling",
    "Plan trips and accommodation.",
    "The travel system considers geography, departure and arrival dates, costs and fatigue. Choose travel class, hotel and accompanying staff when preparing for events.",
    [
      "schedule-travel"
    ]
  ],
  [
    "singles",
    "ATP & WTA singles",
    "Compete on the ATP or WTA tour.",
    "Your player belongs to either ATP or WTA, with separate singles rankings and tournament results. Human and AI players compete within their respective world.",
    [
      "singles-rankings"
    ]
  ],
  [
    "doubles",
    "Doubles competition",
    "Find a partner and compete.",
    "Doubles has its own tournament applications, partnership results and individual ranking contributions. Singles points do not transfer into doubles.",
    [
      "doubles"
    ]
  ],
  [
    "rankings",
    "Ranking points & progression",
    "Earn and defend ranking points.",
    "Official results generate active ranking contributions with expiration dates. The ranking total is calculated from active points rather than permanent accumulated points.",
    [
      "ranking-points"
    ]
  ],
  [
    "equipment",
    "Equipment & gear",
    "Choose the right match gear.",
    "Use the Gear Room, Inventory and Market to manage rackets, shoes, apparel and accessories. Item condition and surface matching affect equipment benefits.",
    [
      "equipment"
    ]
  ],
  [
    "sponsors",
    "Sponsorships",
    "Negotiate commercial deals.",
    "Main sponsor offers depend on ranking and market eligibility; contracts can include recurring payments and tournament objectives. Technical sponsorship is separate for equipment categories.",
    [
      "main-sponsors",
      "technical-sponsors"
    ]
  ],
  [
    "health",
    "Health, fatigue & recovery",
    "Stay fit and match-ready.",
    "Track fatigue, sharpness, form, injuries and illness. Health restrictions influence whether a player can train or compete.",
    [
      "health",
      "readiness-recovery"
    ]
  ],
  [
    "private-life",
    "Private life & career",
    "Build a lifestyle beyond the court.",
    "Private Life allows eligible Premium players to manage property and other assets, prestige and ownership costs. A one-time starter apartment cannot be resold.",
    [
      "private-life"
    ]
  ],
  [
    "clubs",
    "Tennis clubs & community",
    "Connect with other managers.",
    "Community clubs may include both ATP and WTA players. Apply to join a club, accept an invitation or create one using Coins.",
    [
      "tennis-club"
    ]
  ],
  [
    "national",
    "National associations",
    "Represent your nation.",
    "Membership is voluntary and puts eligible players in the national association's call-up pool. Members can participate in governance and captain elections where eligible.",
    [
      "national-association"
    ]
  ]
] as const

// The feature IDs identify the current cards; each locale supplies the same 20 complete
// five-field entries: title, lead, mechanics, decisions and career value.
const CONTENT = { en, de, sr, es, fr, it, pt, ru } as const
const COPY = {
  "en": [
    "Why",
    "Discover the decisions that shape your professional tennis career, on and off the court.",
    "More info",
    "Back to all features",
    "How it works",
    "Your decisions",
    "Why it matters",
    "Explore more features",
    "Feature not found",
    "Official community",
    "Tennis Legacy Discord",
    "Join our official Discord community to discuss careers, tournaments and tactics, ask questions, report bugs, share ideas and follow game development.",
    "Join Tennis Legacy Discord"
  ],
  "de": [
    "Warum",
    "Entdecke die Entscheidungen, die deine professionelle Tenniskarriere auf und neben dem Platz prägen.",
    "Mehr erfahren",
    "Zurück zu allen Funktionen",
    "So funktioniert es",
    "Deine Entscheidungen",
    "Warum es wichtig ist",
    "Weitere Funktionen entdecken",
    "Funktion nicht gefunden",
    "Offizielle Community",
    "Tennis Legacy Discord",
    "Tritt unserer offiziellen Discord-Community bei, diskutiere Karrieren, Turniere und Taktiken, stelle Fragen, melde Fehler, teile Ideen und verfolge die Spielentwicklung.",
    "Tennis Legacy Discord beitreten"
  ],
  "sr": [
    "Zašto",
    "Otkrij odluke koje oblikuju tvoju profesionalnu tenisku karijeru, na terenu i van njega.",
    "Saznaj više",
    "Nazad na sve funkcije",
    "Kako funkcioniše",
    "Tvoje odluke",
    "Zašto je važno",
    "Istraži ostale funkcije",
    "Funkcija nije pronađena",
    "Zvanična zajednica",
    "Tennis Legacy Discord",
    "Pridruži se našoj zvaničnoj Discord zajednici, razgovaraj o karijerama, turnirima i taktici, postavljaj pitanja, prijavljuj greške, deli ideje i prati razvoj igre.",
    "Pridruži se Tennis Legacy Discordu"
  ],
  "es": [
    "Por qué",
    "Descubre las decisiones que definen tu carrera profesional dentro y fuera de la pista.",
    "Más información",
    "Volver a las funciones",
    "Cómo funciona",
    "Tus decisiones",
    "Por qué importa",
    "Explora más funciones",
    "Función no encontrada",
    "Comunidad oficial",
    "Discord de Tennis Legacy",
    "Únete a nuestra comunidad oficial en Discord para hablar de carreras, torneos y tácticas, hacer preguntas, informar de errores, compartir ideas y seguir el desarrollo del juego.",
    "Únete al Discord de Tennis Legacy"
  ],
  "fr": [
    "Pourquoi",
    "Découvrez les décisions qui façonnent votre carrière professionnelle sur et en dehors du court.",
    "En savoir plus",
    "Retour aux fonctionnalités",
    "Comment ça fonctionne",
    "Vos décisions",
    "Pourquoi c’est important",
    "Découvrez d’autres fonctionnalités",
    "Fonctionnalité introuvable",
    "Communauté officielle",
    "Discord de Tennis Legacy",
    "Rejoignez notre communauté officielle sur Discord pour discuter des carrières, tournois et tactiques, poser des questions, signaler des bugs, partager vos idées et suivre le développement du jeu.",
    "Rejoindre le Discord de Tennis Legacy"
  ],
  "it": [
    "Perché",
    "Scopri le decisioni che plasmano la tua carriera professionale dentro e fuori dal campo.",
    "Scopri di più",
    "Torna alle funzionalità",
    "Come funziona",
    "Le tue decisioni",
    "Perché è importante",
    "Esplora altre funzionalità",
    "Funzionalità non trovata",
    "Comunità ufficiale",
    "Discord di Tennis Legacy",
    "Unisciti alla nostra comunità ufficiale su Discord per discutere carriere, tornei e tattiche, fare domande, segnalare errori, condividere idee e seguire lo sviluppo del gioco.",
    "Unisciti al Discord di Tennis Legacy"
  ],
  "pt": [
    "Porquê",
    "Descobre as decisões que moldam a tua carreira profissional dentro e fora do court.",
    "Mais informações",
    "Voltar às funcionalidades",
    "Como funciona",
    "As tuas decisões",
    "Porque é importante",
    "Explora mais funcionalidades",
    "Funcionalidade não encontrada",
    "Comunidade oficial",
    "Discord do Tennis Legacy",
    "Junta-te à nossa comunidade oficial no Discord para discutir carreiras, torneios e táticas, fazer perguntas, comunicar erros, partilhar ideias e acompanhar o desenvolvimento do jogo.",
    "Entrar no Discord do Tennis Legacy"
  ],
  "ru": [
    "Почему",
    "Откройте для себя решения, определяющие вашу профессиональную карьеру на корте и за его пределами.",
    "Подробнее",
    "К списку возможностей",
    "Как это работает",
    "Ваши решения",
    "Почему это важно",
    "Другие возможности игры",
    "Возможность не найдена",
    "Официальное сообщество",
    "Discord Tennis Legacy",
    "Присоединяйтесь к нашему официальному сообществу в Discord: обсуждайте карьеры, турниры и тактику, задавайте вопросы, сообщайте об ошибках, делитесь идеями и следите за разработкой игры.",
    "Присоединиться к Discord Tennis Legacy"
  ]
} as const

export function WhyTennisLegacy() {
  const { locale } = useLocalization()
  const [mobileExpanded, setMobileExpanded] = useState(false)
  const copy = COPY[locale] ?? COPY.en
  const features = CONTENT[locale] ?? CONTENT.en
  return (
    <section id="features" className="tlg-why-tennis" data-mobile-expanded={mobileExpanded} aria-labelledby="tlg-why-title" lang={locale}>
      <div className="tlg-section">
        <div id="how-it-works" className="tlg-why-heading">
          <span className="tlg-section-eyebrow">{copy[0]} Tennis Legacy</span>
          <h2 id="tlg-why-title" className="tlg-section-title">
            <span className="tlg-why-desktop-title">{copy[0]} Tennis Legacy: Rise to Glory</span>
            <button type="button" className="tlg-why-mobile-toggle" aria-expanded={mobileExpanded} aria-controls="tlg-why-content" onClick={() => setMobileExpanded(value => !value)}>
              <span>{copy[0]} Tennis Legacy: Rise to Glory</span>
              <ChevronDown size={22} aria-hidden="true" />
            </button>
          </h2>
        </div>
        <div id="tlg-why-content" className="tlg-why-content">
          <p className="tlg-section-description tlg-why-intro">{copy[1]}</p>
          <div className="tlg-why-grid">
          {TENNIS_FEATURES.map((feature, index) => {
            const item = features[index]
            return (
              <Link key={feature[0]} to={`/features/${feature[0]}`} className="tlg-why-card" aria-label={`${copy[2]}: ${item[0]}`}>
                <span className="tlg-why-card-copy"><strong>{item[0]}</strong><span>{item[1]}</span></span>
                <span className="tlg-why-card-action" aria-hidden="true"><ArrowRight size={19} /><span>{copy[2]}</span></span>
              </Link>
            )
          })}
          </div>
        </div>
      </div>
    </section>
  )
}

export function TennisDiscordSection() {
  const { locale } = useLocalization()
  const copy = COPY[locale] ?? COPY.en
  return (
    <section id="discord" className="tlg-discord-section" aria-labelledby="tlg-discord-title" lang={locale}>
      <div className="tlg-section">
        <div className="tlg-discord-card">
          <span className="tlg-discord-mark" aria-hidden="true"><MessageCircle size={38} /></span>
          <div className="tlg-discord-copy">
            <span className="tlg-section-eyebrow">{copy[9]}</span>
            <h2 id="tlg-discord-title" className="tlg-section-title">{copy[10]}</h2>
            <p className="tlg-section-description">{copy[11]}</p>
          </div>
          <div style={{display:'flex',flexWrap:'wrap',gap:10,justifyContent:'center'}}>
          <a className="tlg-discord-button" href={DISCORD_INVITE} target="_blank" rel="noopener noreferrer">
            {copy[12]} <ArrowRight size={18} aria-hidden="true" />
          </a>
          <FacebookLink className="tlg-discord-button" />
          </div>
        </div>
      </div>
    </section>
  )
}

export function TennisFeatureDetail() {
  const { featureId } = useParams()
  const { locale } = useLocalization()
  const copy = COPY[locale] ?? COPY.en
  const features = CONTENT[locale] ?? CONTENT.en
  // Keep older marketing links useful after replacing three cards.
  const legacyFeatureIds: Record<string, string> = { 'tournament-path': 'calendar', finance: 'private-life', statistics: 'rankings' }
  const resolvedFeatureId = featureId ? (legacyFeatureIds[featureId] ?? featureId) : undefined
  const index = TENNIS_FEATURES.findIndex(item => item[0] === resolvedFeatureId)
  const item = features[index]
  useEffect(() => { window.scrollTo({ top: 0, behavior: 'auto' }) }, [featureId])
  return (
    <div className="tlg-marketing-page">
      <MarketingHeader />
      <main className="tlg-home-main tlg-why-detail-main" lang={locale}>
        <section className="tlg-why-detail">
          <div className="tlg-section">
            <a className="tlg-why-back" href="/#features"><ArrowLeft size={18} aria-hidden="true" /> {copy[3]}</a>
            {item ? (
              <div className="tlg-why-detail-layout">
                <article className="tlg-why-detail-panel">
                  <header className="tlg-why-detail-header">
                    <span className="tlg-section-eyebrow">Tennis Legacy: Rise to Glory · {String(index + 1).padStart(2, '0')} / {TENNIS_FEATURES.length}</span>
                    <h1 className="tlg-section-title">{item[0]}</h1>
                    <p className="tlg-section-description">{item[1]}</p>
                  </header>
                  {([4, 5, 6] as const).map((labelIndex, sectionIndex) => (
                    <section className="tlg-why-detail-topic" key={labelIndex}>
                      <span className="tlg-why-topic-number" aria-hidden="true">{String(sectionIndex + 1).padStart(2, '0')}</span>
                      <div><h2>{copy[labelIndex]}</h2><p>{item[sectionIndex + 2]}</p></div>
                    </section>
                  ))}
                  <nav className="tlg-why-detail-pagination" aria-label={copy[7]}>
                    {index > 0 && <Link to={`/features/${TENNIS_FEATURES[index - 1][0]}`}><ArrowLeft size={17} aria-hidden="true" /> {features[index - 1][0]}</Link>}
                    {index < TENNIS_FEATURES.length - 1 && <Link to={`/features/${TENNIS_FEATURES[index + 1][0]}`}>{features[index + 1][0]} <ArrowRight size={17} aria-hidden="true" /></Link>}
                  </nav>
                </article>
                <aside className="tlg-why-related">
                  <h2>{copy[7]}</h2>
                  <nav aria-label={copy[7]}>
                    {TENNIS_FEATURES.map((feature, i) => (
                      <Link key={feature[0]} to={`/features/${feature[0]}`} aria-current={i === index ? 'page' : undefined}>{features[i][0]}<ArrowRight size={15} aria-hidden="true" /></Link>
                    ))}
                  </nav>
                </aside>
              </div>
            ) : <h1 className="tlg-section-title">{copy[8]}</h1>}
          </div>
        </section>
      </main>
      <MarketingFooter />
    </div>
  )
}
