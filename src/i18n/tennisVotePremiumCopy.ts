const labels: Record<string, readonly [string,string,string,string]> = {
  "en": [
    "Voting reward Premium",
    "Earned Premium active until",
    "Queued reward days",
    "No subscription or automatic charge. Paid-plan Coin rewards are not included."
  ],
  "de": [
    "Premium aus Abstimmungen",
    "Verdientes Premium aktiv bis",
    "Vorgemerkte Belohnungstage",
    "Kein Abonnement und keine automatische Abbuchung. Coins aus bezahlten Tarifen sind nicht enthalten."
  ],
  "es": [
    "Premium por votación",
    "Premium ganado activo hasta",
    "Días de recompensa pendientes",
    "Sin suscripción ni cobro automático. No incluye las Coins de planes de pago."
  ],
  "fr": [
    "Premium gagné par les votes",
    "Premium gagné actif jusqu’au",
    "Jours de récompense en attente",
    "Aucun abonnement ni prélèvement automatique. Les Coins des offres payantes ne sont pas inclus."
  ],
  "it": [
    "Premium da votazioni",
    "Premium ottenuto attivo fino al",
    "Giorni premio in attesa",
    "Nessun abbonamento o addebito automatico. I Coins dei piani a pagamento non sono inclusi."
  ],
  "pt": [
    "Premium por votação",
    "Premium conquistado ativo até",
    "Dias de recompensa em espera",
    "Sem assinatura ou cobrança automática. Não inclui Coins dos planos pagos."
  ],
  "ru": [
    "Premium за голосование",
    "Заработанный Premium действует до",
    "Дни награды в очереди",
    "Без подписки и автоматического списания. Coins платных тарифов не включены."
  ],
  "sr": [
    "Premium nagrada za glasanje",
    "Zarađeni Premium aktivan do",
    "Dani nagrade na čekanju",
    "Bez pretplate ili automatske naplate. Coins plaćenih paketa nisu uključeni."
  ]
}
export const tennisVotePremiumCopy = (locale:string) => labels[locale] || labels.en
