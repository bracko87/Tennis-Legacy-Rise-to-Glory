# TVC-002: verified Tennis database contract and provider release gates
Read-only production inspection: 2026-12-13. Tennis project cwfznmroiqcyhfkfcrow. No user rows or secrets read; no production writes. Cycling project is not used.

## Actual Tennis contract
- public.user_wallets: user_id UUID PK, coins_balance/lifetime_coins_earned/lifetime_coins_spent bigint nonnegative. public.coin_ledger: user_id, amount integer nonzero, balance_after bigint, entry_type, description, reference_id, created_at. Existing entry_type 'promo' is valid. Use a unique partial index on tennis-vote reward references, a row lock, and atomic wallet/ledger writes. Never use admin adjustments or cycling RPCs.
- public.tennis_premium_trials_v1 has a CHECK requiring seven days (except a specific Dec 10 launch extension), and a unique email claim hash. Do not extend or rewrite this trial. Existing has_active_premium_v1() checks membership and welcome trial; get_my_tennis_premium_trial_v1(p_action) has separate creation and notification behavior and excludes previous purchasers. Add a separate earned entitlement/voucher mechanism; audit callers of has_active_premium_v1, ensure_private_life_starter_home_v1, process_private_life_running_costs_to_current_v1, process_premium_tournament_watch_openings_v1 and any direct membership checks before activation. Do not change Stripe subscriptions, referral grants or paid reward grants.
- Notification catalog and public.emit_notification_v1(uuid,uuid,text,text,text,text,jsonb,text) exist. Use outbox + event_key, localized codes in all eight languages; send only after transaction commit. No notification inserts during this design stage.
- Eligibility: active, email-confirmed, non-anonymous auth user with a human player. Edge verifies JWT and derives user ID from verified session; service-only RPC never accepts an end-user-selected ID. RLS/revocation on every table; no public write access. Backend server time, not browser clock.
- Separate rollout with all providers disabled until evidence is recorded. Keep the approved six-site roster fixed for the initial version, prevent enrollment/settlement if any required provider is not eligible. Optional rating cannot affect rewards. No automatic external voting, no claiming on link click, no pretending external verification.
- Existing useCommerce refresh events: tlg-coin-balance-changed and tlg-premium-status-changed.

## Public provider evidence, checked 2026-12-13
| Provider | Evidence | Release gate |
| --- | --- | --- |
| Vote4Us | https://www.browsergames.cc/en/submit — listing rules, no specific self-confirmed reward permission established | Pending |
| WebGameJp | https://webgame.jp/en/submit and https://webgame.jp/en/terms — IN banner ranking, manipulation forbidden; https://webgame.jp/games/4010 identifies Tennis | Pending: clarify permitted reward and interval; listing alone not a confirmed vote |
| BrowserGamesTop | https://browsergamestop.com/faq — one vote per browser/IP/game/day; https://browsergamestop.com/games/the-free-companies describes callback reward support | Pending: confirm self-confirmation alternative allowed |
| BrowserMMORPG | https://browsermmorpg.com/info_pricing — incentive callbacks for verified listings; https://browsermmorpg.com/info_terms | Pending: verify listing and self-confirmation alternative |
| Arena Top100 | https://www.arena-top100.com/cajkan/faq/ — reward via incentive page, 12-hour voting guidance; https://www.arena-top100.com/terms/ forbids cheating | Pending: confirm Tennis link and self-confirmation alternative |
| Browser Game Radar | Owner-operated portal; no explicit published policy confirming this reward flow was retrieved | Pending: verify portal policy and vote limits |
| OnlineSportManagers | https://mycompany.onlinesportmanagers.com/partnership/ — official partnership material; previous project recorded monthly voting, not five-day external eligibility | Optional no reward; five-day internal marker only; no instruction to vote early |
| Web Game Charts | https://webgamecharts.com/faq — signed reward notice supported; current Tennis listing not verified | Disabled |
Search result excerpts available; direct fetch of some policy pages failed. Do not infer permission for self-confirmation merely because a provider supports signed callbacks. Do not open action/vote URLs during policy research. No external votes submitted. If rules require verification, use compliant callback integration or remove that provider from rewarded participation with a revised approved roster. No live activation until this is resolved.

## Testing and cost control
Use disposable PostgreSQL in GitHub CI with synthetic accounts and a minimal exact wallet contract first. No hosted database created. If a hosted preview becomes necessary, use schema-only branch, record its ID, never copy production user records, verify cleanup immediately after validation. The owner explicitly approved temporary paid testing on 2026-12-13, but no paid resource is required for this stage. No Netlify publishing.
