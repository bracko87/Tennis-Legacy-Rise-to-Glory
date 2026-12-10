// Financial recovery V1: every enabled locale has explicit text, no English fallback for a missing event.
export const recoveryEventKeys = ["low_balance","insufficient","loan_issued","loan_final","repayment","missed_repayment","loan_repaid","bankruptcy","liquidation","rental","rent","rent_ended","debt_recovery","debt_cleared","upcoming_shortfall","obligation_paid","salary_paid"] as const
export const recoveryTransactionCodes = ["emergency_loan_issued","emergency_loan_repayment","emergency_loan_interest","bankruptcy_property_sale","bankruptcy_vehicle_sale","bankruptcy_asset_sale","bankruptcy_investment_sale","bankruptcy_debt_settlement","bankruptcy_salary_settlement","bankruptcy_debt_recovery","monthly_apartment_rent"] as const
const uiKeys = ["title","balance","loansRemaining","loanDebt","residualDebt","pendingSalary","pendingRent","renting","monthlyRent","owned","healthy","atRisk","bankrupt","openFinance","noMessages","loading","error","loan","installments","statusActive","statusRepaid","statusLiquidated","inboxTitle","inboxSubtitle","taxExempt","pendingObligations","pending","purchaseBlocked"] as const
const translations = {
  "en": {
    "ui": [
      "Financial recovery",
      "Available balance",
      "Emergency loans remaining",
      "Loan debt",
      "Remaining bankruptcy debt",
      "Unpaid salaries",
      "Unpaid rent",
      "Rented accommodation",
      "Monthly rent",
      "Not renting",
      "Healthy",
      "At risk",
      "Financial recovery after bankruptcy",
      "Open finances",
      "No financial messages yet.",
      "Loading financial information…",
      "Financial information could not be loaded.",
      "Loan",
      "Installments paid",
      "Active",
      "Repaid",
      "Settled in bankruptcy",
      "Financial department",
      "Mandatory financial notifications",
      "Tax-exempt",
      "Other unpaid obligations",
      "Unpaid / pending",
      "Outstanding financial debt must be settled before purchasing a home."
    ],
    "codes": [
      "Emergency loan received",
      "Emergency loan principal repayment",
      "Emergency loan interest",
      "Forced property sale",
      "Forced vehicle sale",
      "Forced private asset sale",
      "Forced investment liquidation",
      "Bankruptcy debt settlement",
      "Bankruptcy salary settlement",
      "Recovery of outstanding bankruptcy debt",
      "Monthly apartment rent"
    ],
    "events": [
      [
        "Low balance",
        "Your cash balance is ${{balance}}. Review your upcoming expenses."
      ],
      [
        "Insufficient funds",
        "A mandatory payment of ${{required}} cannot be covered with your available ${{balance}}. Review your finances."
      ],
      [
        "Emergency loan {{loan_no}} of 3 issued",
        "You received $10,000. Total repayment: $12,500, in five weekly installments of $2,500. Remaining loans: {{remaining}}."
      ],
      [
        "Final emergency loan",
        "You received your third and final $10,000 loan. Repay $12,500 in five weekly installments. Further uncovered obligations may trigger bankruptcy."
      ],
      [
        "Emergency loan repayment",
        "Loan {{loan_no}}: ${{amount}} paid. Remaining debt: ${{remaining_debt}}."
      ],
      [
        "Missed repayment",
        "Loan {{loan_no}}: an installment of ${{amount}} remains unpaid."
      ],
      [
        "Emergency loan repaid",
        "Loan {{loan_no}} has been fully repaid."
      ],
      [
        "Bankruptcy declared",
        "Your mandatory obligations could no longer be covered after three emergency loans. Your career continues."
      ],
      [
        "Assets liquidated",
        "{{asset_count}} assets sold for ${{proceeds}} at 80% of market value. Debt settled: ${{settled}}; remaining loan debt: ${{remaining_debt}}."
      ],
      [
        "Rental accommodation",
        "You now live in a rented apartment. Monthly rent: ${{monthly_rent}}, until you purchase a new home."
      ],
      [
        "Monthly rent paid",
        "Your apartment rent of ${{amount}} was deducted."
      ],
      [
        "Rental ended",
        "You have purchased a home. New rental charges have ended."
      ],
      [
        "Debt repayment",
        "${{amount}} was used to repay debt. Remaining claim: ${{remaining_debt}}."
      ],
      [
        "Debt settled",
        "All remaining bankruptcy loan debt has been settled."
      ],
      [
        "Upcoming financial shortfall",
        "Within three game days, known mandatory payments total ${{required}}, but your available balance is ${{balance}}. Review your finances."
      ],
      [
        "Outstanding payment settled",
        "A previously unpaid mandatory expense of ${{amount}} has been settled."
      ],
      [
        "Outstanding staff salary paid",
        "A previously unpaid staff salary of ${{amount}} has been settled."
      ]
    ]
  },
  "de": {
    "ui": [
      "Finanzielle Sanierung",
      "Verfügbares Guthaben",
      "Verbleibende Notkredite",
      "Kreditschulden",
      "Verbleibende Insolvenzschulden",
      "Offene Gehälter",
      "Offene Miete",
      "Mietwohnung",
      "Monatliche Miete",
      "Keine Miete",
      "Stabil",
      "Gefährdet",
      "Sanierung nach Insolvenz",
      "Finanzen öffnen",
      "Noch keine Finanznachrichten.",
      "Finanzdaten werden geladen…",
      "Finanzdaten konnten nicht geladen werden.",
      "Kredit",
      "Bezahlte Raten",
      "Aktiv",
      "Getilgt",
      "In Insolvenz abgewickelt",
      "Finanzabteilung",
      "Verpflichtende Finanzmeldungen",
      "Steuerfrei",
      "Weitere offene Verpflichtungen",
      "Offen / nicht bezahlt",
      "Offene Schulden müssen vor dem Kauf eines Zuhauses beglichen werden."
    ],
    "codes": [
      "Notkredit erhalten",
      "Tilgung des Notkredits",
      "Notkreditzinsen",
      "Zwangsverkauf von Immobilien",
      "Zwangsverkauf von Fahrzeugen",
      "Zwangsverkauf privater Vermögenswerte",
      "Zwangsauflösung von Anlagen",
      "Insolvenzschuldentilgung",
      "Gehaltstilgung bei Insolvenz",
      "Tilgung verbleibender Insolvenzschulden",
      "Monatliche Wohnungsmiete"
    ],
    "events": [
      [
        "Niedriges Guthaben",
        "Dein Guthaben beträgt ${{balance}}. Prüfe anstehende Ausgaben."
      ],
      [
        "Unzureichendes Guthaben",
        "Eine Pflichtzahlung von ${{required}} ist mit ${{balance}} nicht gedeckt. Prüfe deine Finanzen."
      ],
      [
        "Notkredit {{loan_no}} von 3 gewährt",
        "Du erhältst 10.000 $. Rückzahlung: 12.500 $ in fünf Wochenraten zu 2.500 $. Verbleibende Kredite: {{remaining}}."
      ],
      [
        "Letzter Notkredit",
        "Du erhältst den dritten und letzten Notkredit über 10.000 $. Tilgung: 12.500 $ in fünf Wochenraten. Weitere ungedeckte Zahlungen können zur Insolvenz führen."
      ],
      [
        "Notkreditrate bezahlt",
        "Kredit {{loan_no}}: ${{amount}} bezahlt. Restschuld: ${{remaining_debt}}."
      ],
      [
        "Rate nicht bezahlt",
        "Kredit {{loan_no}}: Eine Rate über ${{amount}} bleibt offen."
      ],
      [
        "Notkredit getilgt",
        "Kredit {{loan_no}} wurde vollständig getilgt."
      ],
      [
        "Insolvenz erklärt",
        "Deine Pflichtzahlungen konnten nach drei Notkrediten nicht mehr gedeckt werden. Deine Karriere läuft weiter."
      ],
      [
        "Vermögen liquidiert",
        "{{asset_count}} Vermögenswerte zu 80 % des Marktwerts verkauft: ${{proceeds}}. Getilgt: ${{settled}}; restliche Kreditschulden: ${{remaining_debt}}."
      ],
      [
        "Mietwohnung",
        "Du wohnst jetzt zur Miete. Monatlich ${{monthly_rent}}, bis du ein neues Zuhause kaufst."
      ],
      [
        "Monatsmiete bezahlt",
        "Deine Wohnungsmiete von ${{amount}} wurde abgebucht."
      ],
      [
        "Mietverhältnis beendet",
        "Du hast ein Zuhause gekauft. Es fallen keine neuen Mietzahlungen an."
      ],
      [
        "Schuldentilgung",
        "${{amount}} wurden zur Tilgung verwendet. Restforderung: ${{remaining_debt}}."
      ],
      [
        "Schulden getilgt",
        "Alle verbleibenden Insolvenz-Kreditschulden sind getilgt."
      ],
      [
        "Bevorstehender finanzieller Engpass",
        "In den nächsten drei Spieltagen werden bekannte Pflichtzahlungen von ${{required}} fällig. Dein verfügbares Guthaben beträgt ${{balance}}. Prüfe deine Finanzen."
      ],
      [
        "Offene Zahlung beglichen",
        "Eine zuvor offene Pflichtzahlung von ${{amount}} wurde beglichen."
      ],
      [
        "Offenes Personalgehalt bezahlt",
        "Ein zuvor offenes Personalgehalt von ${{amount}} wurde bezahlt."
      ]
    ]
  },
  "es": {
    "ui": [
      "Recuperación financiera",
      "Saldo disponible",
      "Préstamos de emergencia restantes",
      "Deuda de préstamos",
      "Deuda concursal restante",
      "Sueldos pendientes",
      "Alquiler pendiente",
      "Vivienda alquilada",
      "Alquiler mensual",
      "Sin alquiler",
      "Estable",
      "En riesgo",
      "Recuperación tras la quiebra",
      "Abrir finanzas",
      "Aún no hay mensajes financieros.",
      "Cargando información financiera…",
      "No se pudo cargar la información financiera.",
      "Préstamo",
      "Cuotas pagadas",
      "Activo",
      "Pagado",
      "Liquidado en quiebra",
      "Departamento financiero",
      "Notificaciones financieras obligatorias",
      "Exento de impuestos",
      "Otras obligaciones pendientes",
      "Pendiente / impagado",
      "Debes liquidar las deudas pendientes antes de comprar una vivienda."
    ],
    "codes": [
      "Préstamo de emergencia recibido",
      "Amortización del préstamo de emergencia",
      "Intereses del préstamo de emergencia",
      "Venta forzosa de inmueble",
      "Venta forzosa de vehículo",
      "Venta forzosa de bienes privados",
      "Liquidación forzosa de inversiones",
      "Liquidación de deuda concursal",
      "Pago de sueldos en quiebra",
      "Amortización de deuda concursal pendiente",
      "Alquiler mensual de vivienda"
    ],
    "events": [
      [
        "Saldo bajo",
        "Tu saldo es de ${{balance}}. Revisa los próximos gastos."
      ],
      [
        "Fondos insuficientes",
        "No puedes cubrir un pago obligatorio de ${{required}} con ${{balance}}. Revisa tus finanzas."
      ],
      [
        "Préstamo de emergencia {{loan_no}} de 3",
        "Recibiste 10.000 $. Debes devolver 12.500 $ en cinco cuotas semanales de 2.500 $. Préstamos restantes: {{remaining}}."
      ],
      [
        "Último préstamo de emergencia",
        "Recibiste el tercer y último préstamo de 10.000 $. Devuelve 12.500 $ en cinco cuotas semanales. Otros pagos sin cubrir pueden provocar la quiebra."
      ],
      [
        "Cuota del préstamo pagada",
        "Préstamo {{loan_no}}: pagados ${{amount}}. Deuda restante: ${{remaining_debt}}."
      ],
      [
        "Cuota impagada",
        "Préstamo {{loan_no}}: queda pendiente una cuota de ${{amount}}."
      ],
      [
        "Préstamo pagado",
        "El préstamo {{loan_no}} está totalmente pagado."
      ],
      [
        "Quiebra declarada",
        "Tras tres préstamos de emergencia ya no puedes cubrir tus obligaciones. Tu carrera continúa."
      ],
      [
        "Bienes liquidados",
        "{{asset_count}} bienes vendidos por ${{proceeds}} al 80 % del valor de mercado. Deuda pagada: ${{settled}}; deuda de préstamos restante: ${{remaining_debt}}."
      ],
      [
        "Vivienda alquilada",
        "Ahora vives de alquiler. Pagarás ${{monthly_rent}} al mes hasta comprar una vivienda."
      ],
      [
        "Alquiler mensual pagado",
        "Se descontó el alquiler de ${{amount}}."
      ],
      [
        "Alquiler finalizado",
        "Has comprado una vivienda. No se generarán nuevas rentas."
      ],
      [
        "Amortización de deuda",
        "Se destinaron ${{amount}} a la deuda. Saldo pendiente: ${{remaining_debt}}."
      ],
      [
        "Deuda liquidada",
        "Se ha pagado toda la deuda de préstamos restante tras la quiebra."
      ],
      [
        "Déficit financiero próximo",
        "En los próximos tres días del juego vencen pagos obligatorios conocidos por ${{required}}, pero tu saldo disponible es ${{balance}}. Revisa tus finanzas."
      ],
      [
        "Pago pendiente liquidado",
        "Se ha liquidado un gasto obligatorio pendiente de ${{amount}}."
      ],
      [
        "Sueldo pendiente pagado",
        "Se ha pagado un sueldo pendiente de ${{amount}}."
      ]
    ]
  },
  "fr": {
    "ui": [
      "Redressement financier",
      "Solde disponible",
      "Prêts d’urgence restants",
      "Dette des prêts",
      "Dette restante après faillite",
      "Salaires impayés",
      "Loyers impayés",
      "Logement loué",
      "Loyer mensuel",
      "Sans loyer",
      "Stable",
      "À risque",
      "Redressement après faillite",
      "Ouvrir les finances",
      "Aucun message financier.",
      "Chargement des données financières…",
      "Impossible de charger les données financières.",
      "Prêt",
      "Échéances réglées",
      "Actif",
      "Remboursé",
      "Liquidé en faillite",
      "Service financier",
      "Notifications financières obligatoires",
      "Exonéré d’impôt",
      "Autres obligations impayées",
      "Impayé / en attente",
      "Les dettes en cours doivent être réglées avant d’acheter un logement."
    ],
    "codes": [
      "Prêt d’urgence reçu",
      "Remboursement du capital du prêt",
      "Intérêts du prêt d’urgence",
      "Vente forcée immobilière",
      "Vente forcée de véhicule",
      "Vente forcée de biens privés",
      "Liquidation forcée des placements",
      "Règlement des dettes de faillite",
      "Règlement des salaires en faillite",
      "Remboursement de la dette résiduelle",
      "Loyer mensuel du logement"
    ],
    "events": [
      [
        "Solde faible",
        "Ton solde est de ${{balance}}. Vérifie tes prochaines dépenses."
      ],
      [
        "Fonds insuffisants",
        "Un paiement obligatoire de ${{required}} ne peut être couvert avec ${{balance}}. Vérifie tes finances."
      ],
      [
        "Prêt d’urgence {{loan_no}} sur 3 accordé",
        "Tu reçois 10 000 $. Remboursement : 12 500 $ en cinq échéances hebdomadaires de 2 500 $. Prêts restants : {{remaining}}."
      ],
      [
        "Dernier prêt d’urgence",
        "Tu reçois le troisième et dernier prêt de 10 000 $. Rembourse 12 500 $ en cinq échéances hebdomadaires. Un autre impayé peut entraîner une faillite."
      ],
      [
        "Échéance du prêt réglée",
        "Prêt {{loan_no}} : ${{amount}} réglés. Dette restante : ${{remaining_debt}}."
      ],
      [
        "Échéance impayée",
        "Prêt {{loan_no}} : une échéance de ${{amount}} reste impayée."
      ],
      [
        "Prêt remboursé",
        "Le prêt {{loan_no}} est intégralement remboursé."
      ],
      [
        "Faillite déclarée",
        "Après trois prêts, tu ne peux plus couvrir tes obligations. Ta carrière continue."
      ],
      [
        "Biens liquidés",
        "{{asset_count}} biens vendus pour ${{proceeds}} à 80 % de leur valeur. Dette réglée : ${{settled}} ; dette de prêts restante : ${{remaining_debt}}."
      ],
      [
        "Logement loué",
        "Tu vis désormais en location. Loyer mensuel : ${{monthly_rent}}, jusqu’à l’achat d’un logement."
      ],
      [
        "Loyer réglé",
        "Ton loyer de ${{amount}} a été débité."
      ],
      [
        "Fin de la location",
        "Tu as acheté un logement. Aucun nouveau loyer ne sera dû."
      ],
      [
        "Remboursement de dette",
        "${{amount}} ont été consacrés au remboursement. Dette restante : ${{remaining_debt}}."
      ],
      [
        "Dette réglée",
        "Toute la dette résiduelle des prêts après faillite a été réglée."
      ],
      [
        "Insuffisance de fonds à venir",
        "Dans les trois prochains jours de jeu, les paiements obligatoires connus atteignent ${{required}}, pour un solde disponible de ${{balance}}. Vérifie tes finances."
      ],
      [
        "Paiement en attente réglé",
        "Une dépense obligatoire impayée de ${{amount}} a été réglée."
      ],
      [
        "Salaire en attente réglé",
        "Un salaire impayé de ${{amount}} a été réglé."
      ]
    ]
  },
  "it": {
    "ui": [
      "Risanamento finanziario",
      "Saldo disponibile",
      "Prestiti di emergenza rimanenti",
      "Debito dei prestiti",
      "Debito residuo da fallimento",
      "Stipendi arretrati",
      "Affitto arretrato",
      "Alloggio in affitto",
      "Affitto mensile",
      "Senza affitto",
      "Stabile",
      "A rischio",
      "Risanamento dopo il fallimento",
      "Apri finanze",
      "Nessun messaggio finanziario.",
      "Caricamento dei dati finanziari…",
      "Impossibile caricare i dati finanziari.",
      "Prestito",
      "Rate pagate",
      "Attivo",
      "Rimborsato",
      "Liquidato nel fallimento",
      "Ufficio finanziario",
      "Notifiche finanziarie obbligatorie",
      "Esente da imposte",
      "Altri obblighi insoluti",
      "In sospeso / non pagato",
      "I debiti residui devono essere estinti prima di acquistare una casa."
    ],
    "codes": [
      "Prestito di emergenza ricevuto",
      "Rimborso del capitale del prestito",
      "Interessi del prestito di emergenza",
      "Vendita forzata di immobile",
      "Vendita forzata di veicolo",
      "Vendita forzata di beni privati",
      "Liquidazione forzata degli investimenti",
      "Estinzione del debito da fallimento",
      "Pagamento stipendi in fallimento",
      "Rimborso del debito residuo",
      "Affitto mensile dell’appartamento"
    ],
    "events": [
      [
        "Saldo basso",
        "Il tuo saldo è di ${{balance}}. Controlla le prossime spese."
      ],
      [
        "Fondi insufficienti",
        "Un pagamento obbligatorio di ${{required}} non è coperto dai tuoi ${{balance}}. Controlla le finanze."
      ],
      [
        "Prestito di emergenza {{loan_no}} di 3 concesso",
        "Hai ricevuto 10.000 $. Rimborso: 12.500 $ in cinque rate settimanali da 2.500 $. Prestiti rimanenti: {{remaining}}."
      ],
      [
        "Ultimo prestito di emergenza",
        "Hai ricevuto il terzo e ultimo prestito di 10.000 $. Rimborsa 12.500 $ in cinque rate settimanali. Ulteriori obblighi scoperti possono causare il fallimento."
      ],
      [
        "Rata pagata",
        "Prestito {{loan_no}}: pagati ${{amount}}. Debito residuo: ${{remaining_debt}}."
      ],
      [
        "Rata non pagata",
        "Prestito {{loan_no}}: una rata di ${{amount}} resta insoluta."
      ],
      [
        "Prestito rimborsato",
        "Il prestito {{loan_no}} è stato rimborsato interamente."
      ],
      [
        "Fallimento dichiarato",
        "Dopo tre prestiti non puoi più coprire i tuoi obblighi. La tua carriera continua."
      ],
      [
        "Beni liquidati",
        "{{asset_count}} beni venduti per ${{proceeds}} all’80% del valore di mercato. Debito estinto: ${{settled}}; debito prestiti residuo: ${{remaining_debt}}."
      ],
      [
        "Alloggio in affitto",
        "Ora vivi in affitto. Canone mensile: ${{monthly_rent}}, fino all’acquisto di una casa."
      ],
      [
        "Affitto pagato",
        "È stato addebitato l’affitto di ${{amount}}."
      ],
      [
        "Affitto terminato",
        "Hai acquistato una casa. Non maturano nuovi affitti."
      ],
      [
        "Rimborso del debito",
        "${{amount}} sono stati destinati al rimborso. Debito residuo: ${{remaining_debt}}."
      ],
      [
        "Debito estinto",
        "Tutto il debito residuo dei prestiti dopo il fallimento è stato estinto."
      ],
      [
        "Prossima carenza di fondi",
        "Nei prossimi tre giorni di gioco sono previsti pagamenti obbligatori noti per ${{required}}, ma il saldo disponibile è ${{balance}}. Controlla le finanze."
      ],
      [
        "Pagamento in sospeso saldato",
        "È stata saldata una spesa obbligatoria arretrata di ${{amount}}."
      ],
      [
        "Stipendio arretrato pagato",
        "È stato saldato uno stipendio arretrato di ${{amount}}."
      ]
    ]
  },
  "sr": {
    "ui": [
      "Finansijski oporavak",
      "Raspoloživi novac",
      "Preostali hitni krediti",
      "Dug po kreditima",
      "Preostali dug posle bankrota",
      "Neisplaćene plate",
      "Neplaćena kirija",
      "Iznajmljeni stan",
      "Mesečna kirija",
      "Bez kirije",
      "Stabilno",
      "U riziku",
      "Oporavak posle bankrota",
      "Otvori finansije",
      "Još nema finansijskih poruka.",
      "Učitavanje finansijskih podataka…",
      "Finansijski podaci nisu učitani.",
      "Kredit",
      "Plaćene rate",
      "Aktivan",
      "Otplaćen",
      "Izmiren u bankrotu",
      "Finansijska služba",
      "Obavezna finansijska obaveštenja",
      "Bez poreza",
      "Ostale neplaćene obaveze",
      "Neplaćeno / na čekanju",
      "Pre kupovine doma moraš izmiriti preostale dugove."
    ],
    "codes": [
      "Primljen hitni kredit",
      "Otplata glavnice hitnog kredita",
      "Kamata na hitni kredit",
      "Prinudna prodaja nekretnine",
      "Prinudna prodaja vozila",
      "Prinudna prodaja privatne imovine",
      "Prinudna likvidacija investicija",
      "Izmirenje duga pri bankrotu",
      "Isplata plata pri bankrotu",
      "Otplata preostalog duga posle bankrota",
      "Mesečna kirija za stan"
    ],
    "events": [
      [
        "Nisko stanje",
        "Tvoje stanje je ${{balance}}. Proveri predstojeće troškove."
      ],
      [
        "Nedovoljno sredstava",
        "Obavezno plaćanje od ${{required}} ne možeš pokriti sa ${{balance}}. Proveri finansije."
      ],
      [
        "Odobren hitni kredit {{loan_no}} od 3",
        "Dobio si 10.000 $. Otplata: 12.500 $ u pet nedeljnih rata po 2.500 $. Preostali krediti: {{remaining}}."
      ],
      [
        "Poslednji hitni kredit",
        "Dobio si treći i poslednji kredit od 10.000 $. Vrati 12.500 $ u pet nedeljnih rata. Sledeće nepokrivene obaveze mogu izazvati bankrot."
      ],
      [
        "Rata kredita plaćena",
        "Kredit {{loan_no}}: plaćeno ${{amount}}. Preostali dug: ${{remaining_debt}}."
      ],
      [
        "Rata nije plaćena",
        "Kredit {{loan_no}}: rata od ${{amount}} nije plaćena."
      ],
      [
        "Kredit otplaćen",
        "Kredit {{loan_no}} je potpuno otplaćen."
      ],
      [
        "Proglašen bankrot",
        "Posle tri hitna kredita više ne možeš pokriti obaveze. Tvoja karijera se nastavlja."
      ],
      [
        "Imovina likvidirana",
        "{{asset_count}} stavki prodato za ${{proceeds}} po 80% tržišne vrednosti. Izmireno: ${{settled}}; preostali dug kredita: ${{remaining_debt}}."
      ],
      [
        "Iznajmljeni stan",
        "Sada živiš u iznajmljenom stanu. Mesečna kirija: ${{monthly_rent}}, do kupovine novog doma."
      ],
      [
        "Kirija plaćena",
        "Kirija od ${{amount}} je naplaćena."
      ],
      [
        "Najam završen",
        "Kupio si dom. Nema novih troškova kirije."
      ],
      [
        "Otplata duga",
        "${{amount}} je iskorišćeno za otplatu. Preostali dug: ${{remaining_debt}}."
      ],
      [
        "Dug izmiren",
        "Sav preostali dug po kreditima posle bankrota je izmiren."
      ],
      [
        "Predstojeći nedostatak sredstava",
        "U naredna tri dana igre dospevaju poznate obaveze od ${{required}}, a raspoloživo stanje je ${{balance}}. Proveri finansije."
      ],
      [
        "Neplaćena obaveza izmirena",
        "Prethodno neplaćena obaveza od ${{amount}} je izmirena."
      ],
      [
        "Zaostala plata isplaćena",
        "Prethodno neisplaćena plata od ${{amount}} je izmirena."
      ]
    ]
  },
  "ru": {
    "ui": [
      "Финансовое восстановление",
      "Доступный баланс",
      "Оставшиеся экстренные кредиты",
      "Долг по кредитам",
      "Оставшийся долг после банкротства",
      "Невыплаченные зарплаты",
      "Задолженность по аренде",
      "Арендованное жильё",
      "Ежемесячная аренда",
      "Без аренды",
      "Стабильно",
      "Под угрозой",
      "Восстановление после банкротства",
      "Открыть финансы",
      "Финансовых сообщений пока нет.",
      "Загрузка финансовых данных…",
      "Не удалось загрузить финансовые данные.",
      "Кредит",
      "Оплаченные взносы",
      "Активен",
      "Погашен",
      "Урегулирован при банкротстве",
      "Финансовый отдел",
      "Обязательные финансовые уведомления",
      "Не облагается налогом",
      "Прочие неоплаченные обязательства",
      "Не оплачено / ожидает оплаты",
      "Перед покупкой жилья необходимо погасить оставшиеся долги."
    ],
    "codes": [
      "Получение экстренного кредита",
      "Погашение основного долга",
      "Проценты по экстренному кредиту",
      "Принудительная продажа недвижимости",
      "Принудительная продажа автомобиля",
      "Принудительная продажа личного имущества",
      "Принудительная ликвидация инвестиций",
      "Погашение долга при банкротстве",
      "Выплата зарплат при банкротстве",
      "Погашение остаточного долга",
      "Ежемесячная аренда квартиры"
    ],
    "events": [
      [
        "Низкий баланс",
        "Ваш баланс составляет ${{balance}}. Проверьте предстоящие расходы."
      ],
      [
        "Недостаточно средств",
        "Обязательный платёж ${{required}} не покрывается балансом ${{balance}}. Проверьте финансы."
      ],
      [
        "Выдан экстренный кредит {{loan_no}} из 3",
        "Вы получили 10 000 $. Возврат: 12 500 $ пятью еженедельными взносами по 2 500 $. Осталось кредитов: {{remaining}}."
      ],
      [
        "Последний экстренный кредит",
        "Вы получили третий и последний кредит 10 000 $. Верните 12 500 $ пятью еженедельными взносами. Новые непокрытые обязательства могут привести к банкротству."
      ],
      [
        "Взнос по кредиту оплачен",
        "Кредит {{loan_no}}: оплачено ${{amount}}. Остаток долга: ${{remaining_debt}}."
      ],
      [
        "Просроченный взнос",
        "Кредит {{loan_no}}: взнос ${{amount}} остаётся неоплаченным."
      ],
      [
        "Кредит погашен",
        "Кредит {{loan_no}} полностью погашен."
      ],
      [
        "Объявлено банкротство",
        "После трёх кредитов вы больше не можете покрывать обязательства. Ваша карьера продолжается."
      ],
      [
        "Имущество ликвидировано",
        "Продано {{asset_count}} активов за ${{proceeds}} по 80% рыночной стоимости. Погашено: ${{settled}}; остаток долга по кредитам: ${{remaining_debt}}."
      ],
      [
        "Арендованное жильё",
        "Теперь вы живёте в арендованной квартире. Ежемесячная аренда ${{monthly_rent}} до покупки жилья."
      ],
      [
        "Аренда оплачена",
        "Списана аренда в размере ${{amount}}."
      ],
      [
        "Аренда прекращена",
        "Вы купили жильё. Новые арендные платежи не начисляются."
      ],
      [
        "Погашение долга",
        "На погашение направлено ${{amount}}. Остаток: ${{remaining_debt}}."
      ],
      [
        "Долг погашен",
        "Весь оставшийся долг по кредитам после банкротства погашен."
      ],
      [
        "Предстоящая нехватка средств",
        "В течение трёх игровых дней известные обязательные платежи составят ${{required}}, при доступном балансе ${{balance}}. Проверьте финансы."
      ],
      [
        "Задолженность погашена",
        "Ранее неоплаченный обязательный расход ${{amount}} погашен."
      ],
      [
        "Задолженность по зарплате погашена",
        "Ранее неоплаченная зарплата ${{amount}} выплачена."
      ]
    ]
  },
  "pt": {
    "ui": [
      "Recuperação financeira",
      "Saldo disponível",
      "Empréstimos de emergência restantes",
      "Dívida dos empréstimos",
      "Dívida restante da falência",
      "Salários pendentes",
      "Aluguel pendente",
      "Moradia alugada",
      "Aluguel mensal",
      "Sem aluguel",
      "Estável",
      "Em risco",
      "Recuperação após falência",
      "Abrir finanças",
      "Nenhuma mensagem financeira.",
      "Carregando dados financeiros…",
      "Não foi possível carregar os dados financeiros.",
      "Empréstimo",
      "Parcelas pagas",
      "Ativo",
      "Quitado",
      "Liquidado na falência",
      "Departamento financeiro",
      "Notificações financeiras obrigatórias",
      "Isento de impostos",
      "Outras obrigações pendentes",
      "Pendente / não pago",
      "É necessário quitar as dívidas pendentes antes de comprar uma moradia."
    ],
    "codes": [
      "Empréstimo de emergência recebido",
      "Amortização do empréstimo de emergência",
      "Juros do empréstimo de emergência",
      "Venda forçada de imóvel",
      "Venda forçada de veículo",
      "Venda forçada de bens privados",
      "Liquidação forçada de investimentos",
      "Quitação de dívida na falência",
      "Pagamento de salários na falência",
      "Amortização da dívida residual",
      "Aluguel mensal do apartamento"
    ],
    "events": [
      [
        "Saldo baixo",
        "Seu saldo é de ${{balance}}. Verifique as próximas despesas."
      ],
      [
        "Fundos insuficientes",
        "Um pagamento obrigatório de ${{required}} não pode ser coberto com ${{balance}}. Verifique suas finanças."
      ],
      [
        "Empréstimo de emergência {{loan_no}} de 3 concedido",
        "Você recebeu US$ 10.000. Devolução: US$ 12.500 em cinco parcelas semanais de US$ 2.500. Empréstimos restantes: {{remaining}}."
      ],
      [
        "Último empréstimo de emergência",
        "Você recebeu o terceiro e último empréstimo de US$ 10.000. Devolva US$ 12.500 em cinco parcelas semanais. Novas obrigações descobertas podem provocar falência."
      ],
      [
        "Parcela paga",
        "Empréstimo {{loan_no}}: ${{amount}} pagos. Dívida restante: ${{remaining_debt}}."
      ],
      [
        "Parcela não paga",
        "Empréstimo {{loan_no}}: uma parcela de ${{amount}} está pendente."
      ],
      [
        "Empréstimo quitado",
        "O empréstimo {{loan_no}} foi integralmente quitado."
      ],
      [
        "Falência declarada",
        "Após três empréstimos você não consegue mais cobrir suas obrigações. Sua carreira continua."
      ],
      [
        "Bens liquidados",
        "{{asset_count}} bens vendidos por ${{proceeds}} a 80% do valor de mercado. Dívida quitada: ${{settled}}; dívida restante dos empréstimos: ${{remaining_debt}}."
      ],
      [
        "Moradia alugada",
        "Agora você mora de aluguel. Aluguel mensal: ${{monthly_rent}}, até comprar uma nova moradia."
      ],
      [
        "Aluguel pago",
        "O aluguel de ${{amount}} foi debitado."
      ],
      [
        "Fim do aluguel",
        "Você comprou uma moradia. Não haverá novas cobranças de aluguel."
      ],
      [
        "Amortização da dívida",
        "${{amount}} foram usados para pagar a dívida. Saldo restante: ${{remaining_debt}}."
      ],
      [
        "Dívida quitada",
        "Toda a dívida restante dos empréstimos após a falência foi quitada."
      ],
      [
        "Falta de fundos prevista",
        "Nos próximos três dias do jogo, os pagamentos obrigatórios conhecidos somam ${{required}}, mas seu saldo disponível é ${{balance}}. Verifique suas finanças."
      ],
      [
        "Pagamento pendente quitado",
        "Uma despesa obrigatória pendente de ${{amount}} foi quitada."
      ],
      [
        "Salário pendente pago",
        "Um salário pendente de ${{amount}} foi pago."
      ]
    ]
  }
} as const
type Locale = keyof typeof translations
type Branch = Record<string, unknown>
const object = (value: unknown): Branch => value && typeof value === 'object' ? value as Branch : {}
export function withRecoveryInterface(locale: string, base: Branch) {
  const d = translations[locale as Locale] ?? translations.en
  const ui = Object.fromEntries(uiKeys.map((k,i)=>[k,d.ui[i]]))
  const codes = Object.fromEntries(recoveryTransactionCodes.map((k,i)=>[k,d.codes[i]]))
  const templates = Object.fromEntries(recoveryEventKeys.map((k,i)=>['finance_recovery_'+k,{title:d.events[i][0],message:d.events[i][1]}]))
  const notifications=object(base.notifications), finance=object(base.financePage)
  return {...base, financialRecovery:{...ui,codes},
    financePage:{...finance,categories:{...object(finance.categories),financial_recovery:d.ui[0]}},
    notifications:{...notifications,categories:{...object(notifications.categories),finance:object(notifications.categories).finance ?? d.ui[0]},templates:{...object(notifications.templates),...templates}}
  }
}
