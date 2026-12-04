import type { ManualChapter, ManualSection } from './types'
import { getLiveTacticsGuide } from '../liveTacticsGuide'
type Copy = {title:string;summary:string;workflow:string[];modelTitle:string;model:string[];tipsTitle:string;tips:string[];overviewTitle:string;overview:string[];equipTitle:string;equip:string;prefsTitle:string;prefs:string;fallback:string;language:string}
export const liveManualCopy:Record<string,Copy> = {
  "en": {
    "title": "Live match management and tactical effects",
    "summary": "How to follow live singles, submit tactics safely and interpret the actual advantages, costs and limits of each command.",
    "workflow": [
      "Eligible ordinary ATP/WTA singles use the continuous live selector, subject to eligibility, safety and capacity. If not admitted, the existing match system handles the match. Doubles and national-team routing remain separate; this guide describes live singles only.",
      "The live window shows players, sets won, individual set columns and the current game. The point-by-point feed shows recently revealed points, not predictions. The match runs at real-time 1× speed and continues if you leave; closing the window does not stop it.",
      "Choose changes in any of the nine dropdowns. Hold the single information icon in the tactics header for three seconds (keyboard activation is also supported) to open the scrollable reference for all nine categories. Nothing is expanded beneath individual dropdowns. Reading it does not submit tactics. Keep current leaves the active setting unchanged.",
      "Only the owner of a participating player can coach that player. Prepare changes while watching, then use Apply next-game tactics when the coaching window opens. A server confirmation means the patch was accepted for the next game, not that already played points change. If the connection drops, the clock pauses, the match finalizes or the window closes, wait for the next valid window; failed drafts remain available. Spectators cannot coach.",
      "Live statistics use only points already revealed. Fatigue, focus and confidence change as the match progresses; longer fatigue bars mean more tiredness. Solid bars show exact own values or authorized analyst data; striped bands are estimates. A dash means information unavailable. Match-start skill comparison can be expanded or hidden. An analyst can provide exact opponent ratings when authorized."
    ],
    "modelTitle": "How the model works",
    "model": [
      "Tactics alter point-winning probabilities, first-serve reliability, ace and double-fault chances, error modifiers, rally length and/or physical exertion. They do not directly award points or guarantee victory. Strong technique, stamina, fitness, fatigue, focus, opponent characteristics, surface and relevant equipment/health effects matter. The two sides are calculated independently.",
      "The percentages in this reference are internal model modifiers before limits, not guaranteed match-stat changes. Error modifiers are used for eligible lost ordinary points, not the percentage of all points. The combined tactical probability and exertion modifiers are bounded. Different choices can interact, and a neutral option adds no special modifier. Selecting several attacking options does not guarantee a net advantage.",
      "In ordinary points, the base fatigue cost is 0.115 for a short rally and 0.28 for a long rally; aces/double faults cost 0.035. Stamina and fitness scale these costs, and exertion modifiers change them. Ordinary-rally exertion is bounded at 0.8–1.4 before context effects. Fatigue can lower effective ratings and focus. For example, aggressive approach alone increases an ordinary rally's exertion multiplier from 1.00 to 1.12; it is not an increase of 12 fatigue points.",
      "The career condition and equipment records are settled after the match using official career rules. Do not equate the live fatigue meter or an internal probability modifier with the final career fatigue increment, equipment wear or ranking points. Ranking publication and tournament prize rules are separate."
    ],
    "tipsTitle": "Practical decisions",
    "tips": [
      "Against a weaker backhand, target that wing rather than a strong forehand. If the opponent's stronger wing is targeted, the same modifier can become negative.",
      "A strong, fresh server may gain from power serving, but a tired server with double faults may prefer a safe first serve. Compare first serves in, aces and double faults over several games.",
      "A fitter player on clay may extend rallies to pressure a tired opponent. A tired player with strong serve/forehand may shorten points. Combine with movement or stamina targeting only when the matchup supports it.",
      "Aggressive approach and aggressive risk are separate controls. The former increases ordinary-rally exertion; the latter increases the error modifier but has no independent fatigue multiplier. Body placement currently has no explicit negative modifier. Do not assume every choice has a separate fatigue cost or a fully symmetric trade-off."
    ],
    "overviewTitle": "Updated Overview panels",
    "overview": [
      "Next match: open the clickable next-match box for the scheduled match. Its real-time countdown changes to Live when the match starts; opening it takes you to the match window.",
      "Previous result: set scores appear in individual labeled columns, from your player's perspective. Click the score box to open the match. Latest tour results show both players, match score, set scores, tournament and round in aligned rows; clickable rows open the match.",
      "Equipment & Staff displays condition bars for equipped items and weekly staff payroll; select the relevant row to open the management page. Private Life previews major property and transport assets with previous/next arrows, holdings count and investment value, and links to the full page; access to premium features is still governed by the account."
    ],
    "equipTitle": "Sponsored equipment filter",
    "equip": "In the Equipment marketplace, enable Sponsored equipment only to show non-accessory products covered by an active technical sponsor. The filter combines with category and sort; if no matching products exist, the list is empty. Sponsorship discounts follow the contract and are not unlimited free items.",
    "prefsTitle": "Real-time time zone and game version",
    "prefs": "Preferences lets you choose Automatic or a real-world time zone. Supported real-world schedule times use that zone; the in-game calendar and game speed do not change. The sidebar build version identifies the published website revision and changes automatically on new builds.",
    "fallback": "The new live tactics and updated interface sections are fully translated. Older chapters without a local edition retain English until translated.",
    "language": "English"
  },
  "de": {
    "title": "Live-Matchmanagement und Taktikeffekte",
    "summary": "Live-Einzel verfolgen, Taktiken sicher übermitteln und ihre tatsächlichen Vorteile, Kosten und Grenzen verstehen.",
    "workflow": [
      "Geeignete reguläre ATP-/WTA-Einzel werden abhängig von Berechtigung, Sicherheit und Kapazität fortlaufend für die Live-Engine ausgewählt. Nicht aufgenommene Matches laufen im bisherigen System. Doppel und Nationalteams sind getrennt; dieser Leitfaden betrifft Live-Einzel.",
      "Das Matchfenster zeigt Spieler, gewonnene Sätze, einzelne Satzspalten und das aktuelle Spiel. Der Punktverlauf zeigt nur bereits angezeigte Punkte. Das Match läuft in Echtzeit mit 1× und wird beim Verlassen nicht gestoppt.",
      "Wähle Änderungen in den neun Auswahlfeldern. Halte das einzige Informationssymbol im Taktikkopf drei Sekunden (Tastaturaktivierung ist ebenfalls möglich), um den scrollbaren Leitfaden für alle neun Kategorien zu öffnen. Unter den einzelnen Auswahlfeldern wird nichts aufgeklappt. Lesen sendet keine Taktik. Aktuell beibehalten lässt die Einstellung unverändert.",
      "Nur der Besitzer eines teilnehmenden Spielers kann dessen Taktik ändern. Bereite Änderungen vor und bestätige sie im offenen Coaching-Fenster. Die Serverbestätigung gilt für das nächste Spiel, nicht für bereits gespielte Punkte. Bei Verbindungsverlust, Pause, Abschluss oder geschlossenem Fenster auf das nächste gültige Fenster warten; fehlgeschlagene Entwürfe bleiben erhalten. Zuschauer können nicht coachen.",
      "Die Live-Statistik enthält nur angezeigte Punkte. Ermüdung, Konzentration und Selbstvertrauen verändern sich im Match. Längere Ermüdungsbalken bedeuten mehr Müdigkeit. Durchgehende Balken zeigen eigene Werte oder autorisierte Analystendaten; gestreifte Bereiche sind Schätzungen. Ein Strich bedeutet fehlende Daten. Der Fähigkeitsvergleich zu Matchbeginn lässt sich ein- und ausblenden."
    ],
    "modelTitle": "So funktioniert die Simulation",
    "model": [
      "Taktiken verändern Punktchancen, Zuverlässigkeit des ersten Aufschlags, Ass- und Doppelfehlerchancen, Fehlermodifikatoren, Ballwechsellänge und/oder Kraftaufwand. Sie vergeben keine Punkte direkt und garantieren keinen Sieg. Technik, Ausdauer, Fitness, Ermüdung, Konzentration, Gegner, Belag und relevante Ausrüstungs-/Gesundheitseffekte beeinflussen das Ergebnis. Beide Seiten werden unabhängig berechnet.",
      "Die Prozente sind interne Modifikatoren vor Begrenzungen, keine garantierten Statistikänderungen. Fehlermodifikatoren gelten für geeignete verlorene normale Punkte, nicht für alle Punkte. Die kombinierten Wahrscheinlichkeits- und Kraftaufwandsmodifikatoren sind begrenzt. Neutrale Optionen fügen keinen besonderen Modifikator hinzu; mehrere Angriffsoptionen garantieren keinen Nettovorteil.",
      "Grundkosten der Ermüdung: 0,115 bei kurzem Ballwechsel, 0,28 bei langem Ballwechsel und 0,035 bei Ass/Doppelfehler. Ausdauer und Fitness skalieren die Kosten. Der Kraftaufwandsfaktor normaler Ballwechsel liegt vor Kontexteffekten zwischen 0,8 und 1,4. Ermüdung kann effektive Werte und Konzentration reduzieren. Der aggressive Spielansatz allein erhöht den Faktor von 1,00 auf 1,12, nicht die Ermüdung um 12 Punkte.",
      "Karrierezustand und Ausrüstungsverschleiß werden nach offiziellen Karriereregeln nach dem Match verbucht. Die Live-Ermüdung oder ein interner Wahrscheinlichkeitsmodifikator entspricht nicht direkt der endgültigen Karriereermüdung, dem Verschleiß oder Ranglistenpunkten. Ranglistenveröffentlichung und Preisgeld folgen eigenen Regeln."
    ],
    "tipsTitle": "Praktische Entscheidungen",
    "tips": [
      "Spiele auf eine schwächere Rückhand statt auf eine starke Vorhand; ein starkes Ziel kann den Modifikator negativ machen.",
      "Ein frischer starker Aufschläger profitiert möglicherweise vom Kraftaufschlag. Bei Müdigkeit und Doppelfehlern kann ein sicherer erster Aufschlag helfen. Vergleiche die Statistik über mehrere Spiele.",
      "Ein fitter Spieler auf Sand kann lange Ballwechsel nutzen; ein müder Spieler mit starkem Aufschlag/Vorhand kann Punkte verkürzen. Bewegung oder Ausdauer nur passend zum Gegner anvisieren.",
      "Aggressiver Spielansatz und aggressives Risiko sind getrennte Einstellungen. Nur der Spielansatz erhöht den Kraftaufwand unabhängig; das Risiko erhöht den Fehlermodifikator. Körperaufschlag hat derzeit keinen expliziten negativen Modifikator. Nicht jede Wahl hat eine symmetrische Gegenwirkung."
    ],
    "overviewTitle": "Aktualisierte Übersichtsbereiche",
    "overview": [
      "Nächstes Match: Die anklickbare Matchbox öffnet das geplante Match. Der Echtzeit-Countdown wechselt beim Start zu Live.",
      "Vorheriges Ergebnis: beschriftete Satzspalten aus Sicht des eigenen Spielers; Klick auf die Ergebnisbox öffnet das Match. Neueste Tourergebnisse zeigen beide Spieler, Match- und Satzstand, Turnier und Runde in ausgerichteten, anklickbaren Zeilen.",
      "Ausrüstung & Personal zeigt Zustandsbalken und wöchentliche Personalkosten mit Links. Privatleben zeigt große Immobilien und Transportmittel mit Vor-/Zurückpfeilen, Anzahl und Wert der Anlagen sowie Link zur Vollansicht; Premium-Zugang bleibt kontogesteuert."
    ],
    "equipTitle": "Filter für gesponserte Ausrüstung",
    "equip": "Im Ausrüstungsmarkt zeigt der Filter Nur gesponserte Ausrüstung Produkte (keine Accessoires), die von einem aktiven technischen Sponsor abgedeckt sind. Kategorie und Sortierung gelten weiterhin. Ohne passende Produkte bleibt die Liste leer. Rabatte richten sich nach dem Vertrag; keine unbegrenzten Gratisartikel.",
    "prefsTitle": "Echtzeit-Zeitzone und Spielversion",
    "prefs": "In Einstellungen kann Automatisch oder eine reale Zeitzone gewählt werden. Unterstützte Echtzeit-Termine erscheinen in dieser Zone; Spielkalender und Spieltempo bleiben unverändert. Die Sidebar-Version kennzeichnet den veröffentlichten Website-Build und wird automatisch erhöht.",
    "fallback": "Neue Live-Taktik- und Oberflächenabschnitte sind übersetzt; ältere Abschnitte ohne Lokalisierung bleiben auf Englisch.",
    "language": "Deutsch"
  },
  "sr": {
    "title": "Upravljanje mečom uživo i efekti taktike",
    "summary": "Kako pratiti singl uživo, bezbedno primeniti taktiku i razumeti stvarne prednosti, troškove i ograničenja.",
    "workflow": [
      "Odgovarajući obični ATP/WTA singl mečevi automatski se biraju za igru uživo prema uslovima, bezbednosti i kapacitetu. Ostali idu kroz postojeći sistem. Dubl i reprezentacije su odvojeni; ovaj vodič važi za singl uživo.",
      "Prozor prikazuje igrače, osvojene setove, pojedinačne setove i trenutni gem. Tok poena prikazuje samo otkrivene poene. Meč ide u realnom vremenu 1× i nastavlja se posle izlaska.",
      "Izaberi izmene u devet padajućih menija. Drži jedinu ikonu informacija u zaglavlju taktike tri sekunde (moguća je i aktivacija tastaturom) da otvoriš vodič za svih devet kategorija sa pomeranjem sadržaja. Ispod pojedinačnih menija se ništa ne otvara. Čitanje ne šalje komandu. Zadrži trenutno ne menja aktivnu taktiku.",
      "Samo vlasnik igrača koji učestvuje može menjati njegovu taktiku. Pripremi izmene i primeni ih u otvorenom prozoru. Potvrda servera važi za sledeći gem, ne za odigrane poene. Ako veza pukne, sat je pauziran, meč se završava ili je prozor zatvoren, sačekaj sledeći prozor; neuspele izmene ostaju sačuvane. Gledaoci ne mogu menjati taktiku.",
      "Statistika prikazuje samo otkrivene poene. Umor, fokus i samopouzdanje se menjaju. Duža traka umora znači veći umor. Pune trake su tačne sopstvene ili odobrene analitičke vrednosti, a prugaste procene. Crta znači da podatak nedostaje. Poređenje početnih veština može se otvoriti ili sakriti."
    ],
    "modelTitle": "Kako radi simulacija",
    "model": [
      "Taktika menja šansu osvajanja poena, prvi servis, asove, duple greške, rizik greške, dužinu razmene i/ili napor. Ne dodeljuje direktno poene niti garantuje pobedu. Tehnika, izdržljivost, kondicija, umor, fokus, protivnik, podloga i relevantna oprema/zdravlje utiču na ishod. Obe strane se računaju nezavisno.",
      "Procenti su interni modifikatori pre ograničenja, ne garantovana promena statistike. Modifikator grešaka se primenjuje na odgovarajuće izgubljene obične poene, ne na sve poene. Zbirni modifikatori verovatnoće i napora imaju granice. Neutralno nema poseban efekat; više napadačkih izbora ne garantuje korist.",
      "Osnovni trošak umora je 0,115 za kratku, 0,28 za dugu razmenu i 0,035 za as/duplu grešku. Izdržljivost i kondicija skaliraju trošak. Množilac napora obične razmene je 0,8–1,4 pre drugih efekata. Umor može smanjiti efektivne veštine i fokus. Agresivni pristup sam menja faktor sa 1,00 na 1,12, ne dodaje 12 poena umora.",
      "Stanje karijere i habanje opreme se knjiže posle meča po zvaničnim pravilima. Traka umora uživo ili modifikator nije direktno jednak završnom umoru karijere, habanju ili poenima rang-liste. Objavljivanje rang-liste i nagrade imaju posebna pravila."
    ],
    "tipsTitle": "Praktične odluke",
    "tips": [
      "Ciljaj slabiji bekhend umesto jakog forhenda; ciljanje jačeg udarca može imati negativan efekat.",
      "Odmoran igrač sa jakim servisom može koristiti snažan servis. Umoran igrač sa duplim greškama može izabrati siguran prvi servis. Uporedi statistiku više gemova.",
      "Spremniji igrač na šljaci može produžiti razmene, a umoran sa jakim servisom/forhendom skratiti poene. Kretanje i izdržljivost ciljaj prema protivniku.",
      "Agresivni pristup i agresivni rizik su odvojeni. Pristup povećava napor, rizik povećava greške bez posebnog faktora umora. Servis u telo trenutno nema eksplicitnu kaznu. Ne pretpostavljaj simetričan trošak za sve izbore."
    ],
    "overviewTitle": "Ažurirani paneli pregleda",
    "overview": [
      "Sledeći meč: klikni na karticu meča. Odbrojavanje realnog vremena prelazi u Uživo na početku.",
      "Prethodni rezultat: označene kolone setova iz perspektive tvog igrača; klik otvara meč. Najnoviji rezultati ture prikazuju oba igrača, rezultat, setove, turnir i kolo u poravnatim redovima koji otvaraju meč.",
      "Oprema i osoblje prikazuju trake stanja opreme i nedeljnu platu osoblja sa vezama. Privatni život prikazuje velike nekretnine i prevoz sa strelicama, broj i vrednost ulaganja i vezu do pune stranice; Premium pristup zavisi od naloga."
    ],
    "equipTitle": "Filter sponzorisane opreme",
    "equip": "U marketu opreme filter Samo sponzorisana oprema prikazuje proizvode bez dodataka pokrivene aktivnim tehničkim sponzorom. Kategorija i sortiranje važe; bez odgovarajućih artikala lista je prazna. Popusti zavise od ugovora, nisu neograničeni besplatni artikli.",
    "prefsTitle": "Vremenska zona i verzija igre",
    "prefs": "U podešavanjima izaberi automatsku ili realnu vremensku zonu. Podržani stvarni termini koriste tu zonu, kalendar i brzina igre se ne menjaju. Verzija u bočnom meniju označava objavljenu verziju sajta i automatski napreduje.",
    "fallback": "Novi odeljci taktike i interfejsa su prevedeni. Starija poglavlja bez lokalizacije ostaju na engleskom.",
    "language": "Srpski (latinica)"
  },
  "fr": {
    "title": "Gestion du match en direct et effets tactiques",
    "summary": "Suivre le simple en direct, appliquer les tactiques et comprendre leurs avantages, coûts et limites réels.",
    "workflow": [
      "Les simples ATP/WTA ordinaires admissibles sont sélectionnés en continu selon les conditions, la sécurité et la capacité. Les autres utilisent le système existant. Doubles et équipes nationales restent séparés ; ce guide concerne le simple en direct.",
      "La fenêtre affiche joueurs, sets gagnés, colonnes des sets et jeu en cours. Le fil montre uniquement les points révélés. Le match se déroule en temps réel à 1× et continue si vous quittez la fenêtre.",
      "Choisissez des changements dans les neuf menus. Maintenez l'unique icône d'information dans l'en-tête tactique trois secondes (activation clavier possible) pour ouvrir le guide déroulant des neuf catégories. Rien ne se déploie sous les menus individuels. Lire n'envoie aucune tactique. Conserver le réglage ne change rien.",
      "Seul le propriétaire du joueur participant peut le coacher. Préparez les changements et appliquez-les à l'ouverture de la fenêtre. La confirmation serveur vaut pour le jeu suivant, jamais les points déjà joués. Si la connexion échoue, l'horloge est en pause, le match se termine ou la fenêtre ferme, attendez la prochaine fenêtre valide ; le brouillon est conservé. Les spectateurs ne peuvent pas coacher.",
      "Les statistiques couvrent uniquement les points affichés. Fatigue, concentration et confiance évoluent. Barre de fatigue longue = plus de fatigue. Barres pleines : valeurs propres exactes ou données autorisées de l'analyste ; rayures : estimations. Tiret : donnée indisponible. La comparaison des compétences initiales est repliable."
    ],
    "modelTitle": "Fonctionnement du moteur",
    "model": [
      "Les tactiques modifient les chances de gagner le point, la fiabilité du service, les aces, doubles fautes, erreurs, longueur des échanges et/ou effort. Elles n'attribuent aucun point directement et ne garantissent pas la victoire. Technique, endurance, forme physique, fatigue, concentration, adversaire, surface et effets d'équipement/santé pertinents comptent. Les deux côtés sont calculés séparément.",
      "Les pourcentages sont des modificateurs internes avant limites, pas des changements garantis des statistiques. Les modificateurs de fautes s'appliquent aux points ordinaires perdus admissibles, pas à tous les points. Les effets combinés sur probabilités et effort sont bornés. Les options neutres n'ajoutent rien ; cumuler l'attaque ne garantit pas un gain.",
      "Coût de fatigue de base : 0,115 pour échange court, 0,28 pour long, 0,035 pour ace/double faute. Endurance et forme physique modulent le coût. Facteur d'effort ordinaire entre 0,8 et 1,4 avant contexte. La fatigue réduit potentiellement les valeurs effectives et la concentration. L'approche agressive seule passe de 1,00 à 1,12, pas +12 points de fatigue.",
      "Les effets de carrière et l'usure sont enregistrés après le match selon les règles officielles. La jauge de fatigue en direct ou un modificateur interne n'est pas directement le gain final de fatigue, l'usure ou les points de classement. Publication et primes suivent leurs propres règles."
    ],
    "tipsTitle": "Décisions pratiques",
    "tips": [
      "Ciblez le revers faible plutôt que le coup droit fort ; viser une aile forte peut rendre l'effet négatif.",
      "Un bon serveur frais peut gagner avec le service puissant ; en cas de fatigue et doubles fautes, préférez la première sûre. Comparez plusieurs jeux.",
      "Un joueur endurant sur terre peut prolonger les échanges ; un joueur fatigué au service/coup droit puissant peut les raccourcir. Ciblez déplacements et endurance selon le profil adverse.",
      "Approche agressive et risque agressif sont distincts. L'approche augmente l'effort ; le risque augmente les fautes sans multiplicateur de fatigue séparé. Service au corps : aucun malus explicite actuel. Toutes les options n'ont pas un coût symétrique."
    ],
    "overviewTitle": "Panneaux de l'aperçu mis à jour",
    "overview": [
      "Prochain match : cliquez sur la carte pour l'ouvrir. Le compte à rebours réel passe à Direct au début.",
      "Dernier résultat : colonnes de sets du point de vue de votre joueur ; cliquez sur le score pour ouvrir le match. Derniers résultats du circuit : joueurs, score, sets, tournoi et tour dans des lignes alignées cliquables.",
      "Équipement et staff : barres d'état et salaire hebdomadaire, avec liens. Vie privée : biens immobiliers et transports majeurs, flèches précédent/suivant, nombre et valeur des investissements et lien vers la page ; accès Premium selon le compte."
    ],
    "equipTitle": "Filtre d'équipement sponsorisé",
    "equip": "Dans le marché, activez Équipement sponsorisé uniquement : produits hors accessoires couverts par un sponsor technique actif. Catégorie et tri restent actifs ; sans produit correspondant, la liste est vide. Les remises dépendent du contrat, pas de produits gratuits illimités.",
    "prefsTitle": "Fuseau horaire réel et version",
    "prefs": "Choisissez Automatique ou un fuseau réel dans les préférences. Les horaires réels pris en charge utilisent ce fuseau ; calendrier et vitesse du jeu restent inchangés. La version latérale identifie le site publié et évolue automatiquement.",
    "fallback": "Les nouvelles sections tactiques et d'interface sont traduites. Les anciens chapitres sans édition locale restent en anglais.",
    "language": "Français"
  },
  "es": {
    "title": "Gestión del partido en directo y efectos tácticos",
    "summary": "Sigue el individual en directo, aplica tácticas y comprende sus ventajas, costes y límites reales.",
    "workflow": [
      "Los individuales ATP/WTA ordinarios elegibles se seleccionan continuamente según requisitos, seguridad y capacidad. Los no admitidos usan el sistema existente. Dobles y selecciones nacionales siguen separados; esta guía describe individuales en directo.",
      "La ventana muestra jugadores, sets ganados, columnas de sets y juego actual. El historial solo muestra puntos revelados. El partido transcurre a tiempo real 1× y continúa si sales.",
      "Elige cambios en los nueve menús. Mantén el único icono de información de la cabecera táctica tres segundos (también se puede activar con teclado) para abrir la guía desplazable de las nueve categorías. No se despliega nada debajo de los menús individuales. Leer no envía tácticas. Mantener actual no modifica el ajuste.",
      "Solo el propietario de un jugador participante puede entrenarlo. Prepara cambios y aplícalos al abrirse la ventana. La confirmación del servidor vale para el siguiente juego, no para puntos ya jugados. Si falla la conexión, hay pausa, finalización o ventana cerrada, espera la siguiente; los cambios fallidos se conservan. Los espectadores no pueden intervenir.",
      "Las estadísticas solo incluyen puntos mostrados. Fatiga, concentración y confianza cambian. Una barra de fatiga más larga indica más cansancio. Barras sólidas: valores propios exactos o datos autorizados del analista; rayadas: estimaciones. Guion: no disponible. Puedes desplegar u ocultar la comparación de habilidades iniciales."
    ],
    "modelTitle": "Cómo funciona el motor",
    "model": [
      "Las tácticas modifican probabilidades de ganar puntos, fiabilidad del saque, aces, dobles faltas, errores, longitud de peloteo y/o esfuerzo. No conceden puntos directamente ni garantizan victoria. Técnica, resistencia, forma física, fatiga, concentración, rival, superficie y efectos pertinentes de equipo/salud influyen. Los dos lados se calculan independientemente.",
      "Los porcentajes son modificadores internos antes de límites, no cambios garantizados en estadísticas. Los modificadores de errores se aplican a puntos ordinarios perdidos elegibles, no a todos los puntos. Probabilidad y esfuerzo combinados están limitados. Los ajustes neutros no añaden modificador; acumular ataque no garantiza ventaja.",
      "Coste base de fatiga: 0,115 en peloteo corto, 0,28 largo y 0,035 ace/doble falta. Resistencia y forma física escalan el coste. Factor de esfuerzo normal entre 0,8 y 1,4 antes del contexto. La fatiga puede reducir habilidades efectivas y concentración. El enfoque agresivo solo cambia el factor de 1,00 a 1,12, no suma 12 puntos de fatiga.",
      "La condición de carrera y el desgaste se registran tras el partido según las reglas oficiales. La barra en directo o modificador interno no equivale directamente a fatiga final, desgaste o puntos de ranking. Publicación de ranking y premios siguen sus propias reglas."
    ],
    "tipsTitle": "Decisiones prácticas",
    "tips": [
      "Ataca un revés débil en vez de una derecha fuerte; apuntar al golpe fuerte puede producir un efecto negativo.",
      "Un buen sacador fresco puede beneficiarse del saque potente. Con fatiga y dobles faltas, el primer saque seguro puede ayudar. Compara varios juegos.",
      "Un jugador resistente en tierra puede prolongar peloteos; uno cansado con buen saque/derecha puede acortarlos. Elige movimiento o resistencia según el rival.",
      "Enfoque agresivo y riesgo agresivo son distintos. El enfoque aumenta esfuerzo; el riesgo aumenta errores sin factor independiente de fatiga. Saque al cuerpo no tiene penalización explícita actualmente. No todas las opciones tienen costes simétricos."
    ],
    "overviewTitle": "Paneles de resumen actualizados",
    "overview": [
      "Próximo partido: abre la tarjeta clicable. La cuenta atrás real pasa a Directo cuando comienza.",
      "Resultado anterior: columnas de sets desde tu jugador; haz clic en el marcador. Últimos resultados muestran jugadores, marcador, sets, torneo y ronda en filas alineadas clicables.",
      "Equipo y personal: barras de condición y nómina semanal, con enlaces. Vida privada: propiedades y transporte importantes con flechas, número y valor de inversiones y enlace a la página; acceso Premium según cuenta."
    ],
    "equipTitle": "Filtro de equipo patrocinado",
    "equip": "En el mercado activa Solo equipo patrocinado para ver productos no accesorios cubiertos por patrocinador técnico activo. Categoría y orden siguen vigentes; sin coincidencias la lista queda vacía. Descuentos según contrato, no artículos gratis ilimitados.",
    "prefsTitle": "Zona horaria real y versión",
    "prefs": "En Preferencias elige Automática o zona horaria real. Los horarios reales compatibles usan esa zona; calendario y velocidad del juego no cambian. La versión lateral identifica la web publicada y avanza automáticamente.",
    "fallback": "Las nuevas secciones de tácticas e interfaz están traducidas. Los capítulos antiguos sin edición local permanecen en inglés.",
    "language": "Español"
  },
  "it": {
    "title": "Gestione della partita in diretta ed effetti tattici",
    "summary": "Segui il singolare in diretta, applica tattiche e comprendi vantaggi, costi e limiti reali.",
    "workflow": [
      "I singolari ATP/WTA ordinari idonei sono selezionati continuamente secondo requisiti, sicurezza e capacità. I non ammessi usano il sistema esistente. Doppi e nazionali restano separati; guida per singolari in diretta.",
      "La finestra mostra giocatori, set vinti, colonne set e gioco corrente. Il flusso mostra solo punti rivelati. La partita procede in tempo reale 1× e continua se esci.",
      "Scegli modifiche nei nove menu. Tieni premuta l'unica icona informazioni nell'intestazione tattica per tre secondi (anche attivazione da tastiera) per aprire la guida scorrevole di tutte le nove categorie. Nulla si espande sotto i singoli menu. Leggere non invia comandi. Mantieni attuale lascia invariato il valore.",
      "Solo il proprietario di un giocatore partecipante può allenarlo. Prepara modifiche e applicale quando la finestra è aperta. La conferma server vale per il gioco successivo, non i punti già giocati. Se cade la connessione, c'è pausa, finalizzazione o finestra chiusa, attendi la prossima; le modifiche fallite restano. Gli spettatori non possono intervenire.",
      "Le statistiche coprono solo punti mostrati. Fatica, concentrazione e fiducia cambiano. Barre di fatica più lunghe indicano maggiore stanchezza. Barre piene: valori propri esatti o dati autorizzati dell'analista; tratteggiate: stime. Trattino: non disponibile. Il confronto delle abilità iniziali è espandibile."
    ],
    "modelTitle": "Come funziona il motore",
    "model": [
      "Le tattiche modificano probabilità di vincere punti, affidabilità del servizio, ace, doppi falli, errori, durata degli scambi e/o sforzo. Non assegnano direttamente punti né garantiscono vittoria. Tecnica, resistenza, forma fisica, fatica, concentrazione, avversario, superficie ed effetti pertinenti attrezzatura/salute contano. I due lati sono calcolati separatamente.",
      "Le percentuali sono modificatori interni prima dei limiti, non variazioni garantite delle statistiche. I modificatori errori valgono per punti ordinari persi idonei, non tutti i punti. Probabilità e sforzo combinati sono limitati. Opzioni neutre non aggiungono modificatori; sommare attacchi non garantisce un vantaggio.",
      "Costo base fatica: 0,115 scambio breve, 0,28 lungo e 0,035 ace/doppio fallo. Resistenza e forma fisica scalano il costo. Fattore sforzo ordinario 0,8–1,4 prima del contesto. Fatica può ridurre valori effettivi e concentrazione. Il solo approccio aggressivo cambia il fattore da 1,00 a 1,12, non aggiunge 12 punti fatica.",
      "Condizione di carriera e usura vengono registrate dopo la partita secondo le regole ufficiali. Indicatore live o modificatore interno non equivale direttamente alla fatica finale, usura o punti classifica. Pubblicazione e premi hanno regole proprie."
    ],
    "tipsTitle": "Decisioni pratiche",
    "tips": [
      "Mira al rovescio debole anziché al dritto forte; colpire il lato forte può produrre effetto negativo.",
      "Un forte battitore fresco può guadagnare dal servizio potente. Con fatica e doppi falli, prima sicura può aiutare. Confronta più giochi.",
      "Un giocatore resistente sulla terra può allungare gli scambi; uno stanco con servizio/dritto forte può accorciarli. Scegli movimento o resistenza in base al rivale.",
      "Approccio e rischio aggressivi sono distinti. Approccio aumenta sforzo, rischio aumenta errori senza fattore fatica indipendente. Servizio al corpo non ha malus esplicito attualmente. Non tutte le opzioni hanno costi simmetrici."
    ],
    "overviewTitle": "Pannelli panoramica aggiornati",
    "overview": [
      "Prossima partita: apri la scheda cliccabile. Il conto alla rovescia reale diventa Diretta quando inizia.",
      "Ultimo risultato: colonne set dal punto di vista del tuo giocatore; clicca il punteggio. Ultimi risultati mostrano giocatori, risultato, set, torneo e turno in righe allineate cliccabili.",
      "Attrezzatura e staff: barre condizione e stipendi settimanali, con link. Vita privata: immobili e trasporti principali con frecce, numero e valore investimenti e link alla pagina; accesso Premium secondo account."
    ],
    "equipTitle": "Filtro attrezzatura sponsorizzata",
    "equip": "Nel mercato attiva Solo attrezzatura sponsorizzata per prodotti non accessori coperti da sponsor tecnico attivo. Categoria e ordine restano; senza corrispondenze lista vuota. Sconti secondo contratto, non articoli gratuiti illimitati.",
    "prefsTitle": "Fuso orario reale e versione",
    "prefs": "In Preferenze scegli Automatico o fuso orario reale. Gli orari reali supportati usano quel fuso; calendario e velocità di gioco non cambiano. La versione laterale identifica il sito pubblicato e avanza automaticamente.",
    "fallback": "Nuove sezioni tattiche e interfaccia tradotte. I capitoli precedenti senza edizione locale rimangono in inglese.",
    "language": "Italiano"
  },
  "pt": {
    "title": "Gestão da partida ao vivo e efeitos táticos",
    "summary": "Acompanhe simples ao vivo, aplique táticas e entenda vantagens, custos e limites reais.",
    "workflow": [
      "Simples ATP/WTA comuns elegíveis são selecionados continuamente conforme requisitos, segurança e capacidade. Os não admitidos usam o sistema existente. Duplas e seleções nacionais ficam separadas; guia de simples ao vivo.",
      "A janela mostra jogadores, sets vencidos, colunas de sets e game atual. O histórico mostra apenas pontos revelados. A partida ocorre em tempo real 1× e continua se você sair.",
      "Escolha alterações nos nove menus. Segure o único ícone de informação no cabeçalho de táticas por três segundos (ativação por teclado também possível) para abrir o guia rolável das nove categorias. Nada se expande abaixo dos menus individuais. Ler não envia táticas. Manter atual não altera o ajuste.",
      "Somente o dono do jogador participante pode treiná-lo. Prepare alterações e aplique na janela aberta. A confirmação do servidor vale para o próximo game, não pontos já jogados. Se houver queda de conexão, pausa, finalização ou janela fechada, aguarde a próxima; alterações com falha ficam guardadas. Espectadores não podem interferir.",
      "Estatísticas incluem apenas pontos exibidos. Fadiga, concentração e confiança mudam. Barra de fadiga longa significa mais cansaço. Barras sólidas: valores próprios exatos ou dados autorizados do analista; listradas: estimativas. Traço: indisponível. Comparação inicial de habilidades pode ser aberta ou ocultada."
    ],
    "modelTitle": "Como funciona o motor",
    "model": [
      "Táticas modificam chance de vencer pontos, confiabilidade do saque, aces, duplas faltas, erros, duração da troca e/ou esforço. Não dão pontos diretamente nem garantem vitória. Técnica, resistência, forma física, fadiga, concentração, adversário, superfície e efeitos relevantes de equipamento/saúde importam. Os dois lados são calculados separadamente.",
      "Percentuais são modificadores internos antes de limites, não alterações garantidas de estatísticas. Modificadores de erro valem para pontos normais perdidos elegíveis, não todos os pontos. Probabilidade e esforço combinados têm limites. Opções neutras não adicionam efeito; somar ataque não garante vantagem.",
      "Custo base de fadiga: 0,115 troca curta, 0,28 longa e 0,035 ace/dupla falta. Resistência e forma física escalam o custo. Fator de esforço normal 0,8–1,4 antes do contexto. Fadiga pode reduzir valores efetivos e concentração. Abordagem agressiva sozinha muda 1,00 para 1,12, não adiciona 12 pontos de fadiga.",
      "Condição de carreira e desgaste são registrados após a partida conforme regras oficiais. Barra ao vivo ou modificador interno não equivale diretamente à fadiga final, desgaste ou pontos de ranking. Publicação e premiação seguem regras próprias."
    ],
    "tipsTitle": "Decisões práticas",
    "tips": [
      "Mire o backhand fraco em vez do forehand forte; mirar o golpe forte pode gerar efeito negativo.",
      "Um bom sacador descansado pode ganhar com saque potente. Com fadiga e duplas faltas, primeiro saque seguro pode ajudar. Compare vários games.",
      "Um jogador resistente no saibro pode prolongar trocas; um cansado com bom saque/forehand pode encurtá-las. Escolha movimentação ou resistência conforme o rival.",
      "Abordagem e risco agressivos são distintos. Abordagem aumenta esforço, risco aumenta erros sem fator de fadiga independente. Saque no corpo não tem penalidade explícita atual. Nem toda opção tem custo simétrico."
    ],
    "overviewTitle": "Painéis de visão geral atualizados",
    "overview": [
      "Próxima partida: abra o cartão clicável. Contagem regressiva real muda para Ao vivo no início.",
      "Resultado anterior: colunas de sets da perspectiva do seu jogador; clique no placar. Últimos resultados mostram jogadores, placar, sets, torneio e rodada em linhas alinhadas clicáveis.",
      "Equipamento e equipe: barras de condição e folha semanal, com links. Vida privada: imóveis e transportes principais com setas, quantidade e valor dos investimentos e link; acesso Premium conforme conta."
    ],
    "equipTitle": "Filtro de equipamento patrocinado",
    "equip": "No mercado ative Apenas equipamento patrocinado para produtos não acessórios cobertos por patrocinador técnico ativo. Categoria e ordenação continuam; sem correspondência a lista fica vazia. Descontos conforme contrato, não itens grátis ilimitados.",
    "prefsTitle": "Fuso horário real e versão",
    "prefs": "Nas preferências escolha Automático ou fuso horário real. Horários reais compatíveis usam esse fuso; calendário e velocidade do jogo não mudam. A versão lateral identifica a página publicada e avança automaticamente.",
    "fallback": "Novas seções de tática e interface traduzidas. Capítulos antigos sem edição local continuam em inglês.",
    "language": "Português"
  },
  "ru": {
    "title": "Управление матчем в эфире и эффекты тактики",
    "summary": "Следите за одиночным матчем, применяйте тактику и понимайте её реальные преимущества, цену и ограничения.",
    "workflow": [
      "Подходящие обычные одиночные матчи ATP/WTA автоматически выбираются с учётом условий, безопасности и ёмкости. Остальные используют прежнюю систему. Парные матчи и сборные остаются отдельными; руководство относится к одиночным матчам в эфире.",
      "Окно показывает игроков, выигранные сеты, столбцы сетов и текущий гейм. Лента содержит только уже показанные очки. Матч идёт в реальном времени 1× и продолжается после выхода.",
      "Выберите изменения в девяти меню. Удерживайте единственный значок информации в заголовке тактики три секунды (можно активировать с клавиатуры), чтобы открыть прокручиваемое руководство по всем девяти категориям. Под отдельными меню ничего не раскрывается. Чтение не отправляет команду. Оставить текущую не меняет настройку.",
      "Только владелец участвующего игрока может менять его тактику. Подготовьте изменения и примените их в открытом окне. Подтверждение сервера относится к следующему гейму, не к сыгранным очкам. При обрыве связи, паузе, завершении матча или закрытии окна дождитесь следующего; неудачные изменения сохраняются. Зрители не могут вмешиваться.",
      "Статистика содержит только показанные очки. Усталость, концентрация и уверенность меняются. Длинная полоса усталости означает большую усталость. Сплошные полосы — точные собственные значения или разрешённые данные аналитика; штрихованные — оценки. Прочерк — нет данных. Сравнение начальных навыков можно раскрыть или скрыть."
    ],
    "modelTitle": "Как работает модель",
    "model": [
      "Тактика меняет вероятность выиграть очко, надёжность подачи, эйсы, двойные ошибки, ошибки, длину розыгрыша и/или усилие. Она не начисляет очки напрямую и не гарантирует победу. Важны техника, выносливость, физическая форма, усталость, концентрация, соперник, покрытие и соответствующие эффекты экипировки/здоровья. Стороны рассчитываются независимо.",
      "Проценты — внутренние модификаторы до ограничений, не гарантированные изменения статистики. Модификаторы ошибок применяются к подходящим проигранным обычным очкам, не ко всем очкам. Суммарные модификаторы вероятности и усилия ограничены. Нейтральный выбор ничего не добавляет; сочетание атакующих настроек не гарантирует выгоду.",
      "Базовая цена усталости: 0,115 короткий розыгрыш, 0,28 длинный и 0,035 эйс/двойная ошибка. Выносливость и форма масштабируют цену. Фактор обычного усилия 0,8–1,4 до контекстных эффектов. Усталость может снижать эффективные навыки и концентрацию. Агрессивный подход сам меняет фактор с 1,00 до 1,12, а не добавляет 12 единиц усталости.",
      "Состояние карьеры и износ записываются после матча по официальным правилам. Полоса усталости в эфире или внутренний модификатор не равны напрямую итоговой усталости, износу или рейтинговым очкам. Публикация рейтинга и призовые имеют отдельные правила."
    ],
    "tipsTitle": "Практические решения",
    "tips": [
      "Играйте на слабый бэкхенд вместо сильного форхенда; выбор сильной стороны может дать отрицательный эффект.",
      "Свежий игрок с сильной подачей может выиграть от мощной подачи. При усталости и двойных ошибках помогает надёжная первая. Сравните несколько геймов.",
      "Выносливый игрок на грунте может удлинять розыгрыши; уставший с сильной подачей/форхендом — сокращать. Цели передвижение и выносливость выбирайте по сопернику.",
      "Агрессивный подход и риск различаются. Подход увеличивает усилие, риск повышает ошибки без отдельного множителя усталости. Подача в корпус пока не имеет явного штрафа. Не все варианты имеют симметричную цену."
    ],
    "overviewTitle": "Обновлённые панели обзора",
    "overview": [
      "Следующий матч: откройте кликабельную карточку. Реальный обратный отсчёт сменяется статусом Эфир при старте.",
      "Предыдущий результат: столбцы сетов с точки зрения вашего игрока; нажмите счёт. Последние результаты тура показывают игроков, счёт, сеты, турнир и раунд в выровненных кликабельных строках.",
      "Экипировка и персонал: полосы состояния и недельная зарплата со ссылками. Личная жизнь: крупная недвижимость и транспорт со стрелками, количество и стоимость инвестиций и ссылка на страницу; Premium определяется аккаунтом."
    ],
    "equipTitle": "Фильтр спонсорской экипировки",
    "equip": "На рынке включите Только спонсорская экипировка: товары без аксессуаров, покрытые активным техническим спонсором. Категория и сортировка сохраняются; без совпадений список пуст. Скидки по договору, не бесконечные бесплатные товары.",
    "prefsTitle": "Реальный часовой пояс и версия",
    "prefs": "В настройках выберите автоматически или реальный часовой пояс. Поддерживаемые реальные сроки показываются в нём; игровой календарь и скорость не меняются. Версия в боковом меню определяет опубликованную сборку и растёт автоматически.",
    "fallback": "Новые разделы тактики и интерфейса переведены. Старые главы без локального издания остаются на английском.",
    "language": "Русский"
  }
}
export function extendLiveManual(chapters:ManualChapter[],locale:string,translateMatchChapter:boolean):ManualChapter[] {
 const c=liveManualCopy[locale]??liveManualCopy.en
 const guide=getLiveTacticsGuide(locale)
 const tacticalSections:ManualSection[]=[
  {title:c.title,paragraphs:c.workflow},
  {title:c.modelTitle,paragraphs:c.model},
  ...guide.groups.map(g=>({title:g.label,table:{headers:[g.label,guide.positive,guide.negative,guide.fact],rows:g.entries.map(e=>[e.label,e.positive,e.negative,e.fact])}})),
  {title:c.tipsTitle,bullets:c.tips},
 ]
 return chapters.map(ch=>{
  if(ch.id==='matches')return {...ch,title:c.title,summary:c.summary,sections:[...(translateMatchChapter?[]:ch.sections),...tacticalSections]}
  if(ch.id==='overview'){const first=ch.sections[0];return {...ch,sections:[...(first?.bullets&&first.bullets.length===9?[{...first,bullets:first.bullets.slice(0,7)},...ch.sections.slice(1)]:ch.sections),{title:c.overviewTitle,paragraphs:c.overview}]}}
  if(ch.id==='equipment')return {...ch,sections:[...ch.sections,{title:c.equipTitle,paragraphs:[c.equip]}]}
  if(ch.id==='preferences-support')return {...ch,sections:[...ch.sections,{title:c.prefsTitle,paragraphs:[c.prefs]}]}
  return ch
 })
}
