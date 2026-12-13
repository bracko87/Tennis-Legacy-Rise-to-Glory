# Tennis Legacy — Voting Challenge (TVC)
Status: TVC-001 local preview implemented; production activation disabled; no database changes or deployment.
Reference: ProPeloton Manager completed feature, release commit 78af308f023a2292a3a4210030e1a8acef9c2de5. Reuse approved behavior, not cycling-specific database code.

## Scope and design
In-game yellow Vote for us button in GameHeader before the Premium action, responsive with accessible modal, keyboard focus and Escape. Use Tennis Legacy identity, logos and links only. Show six candidate daily sites, optional OnlineSportManagers, unavailable Web Game Charts until published/eligible, voluntary Facebook; SlowDen listing stays optional outside reward challenge. No Facebook incentives. Immediate external navigation on user click, no second Vote now link. 30-second timer, explicit truthful confirmation, green confirmation button, prominent green check and localized thank-you after confirmation. No global warning banner; per-site self-confirmation explanation. Persist acceptance, pending timers and completion on server by account; local sandbox uses fake data only, isolated from production and from other accounts. Guests may view links; rewards restricted to eligible permanent confirmed accounts.
The in-game maximum is one confirmation per eligible site per UTC day. External site voting frequency and incentive terms take precedence; self-confirmation is not evidence of an external vote. No automated voting or callbacks required by the reference design. If a candidate cannot permit daily incentivized voting, leave it optional and resolve the required roster before activation. Never start a challenge that requires an unavailable site.

## Tennis-specific link inventory
Source: src/components/layout/MarketingFooter.tsx and src/lib/communityLinks.ts on Tennis main, inspected 2026-12-13. Links copied from actual game, not cycling. Landing pages may require a separate manual vote. Verify eligibility and behavior before enabling, without submitting test votes.
| Provider | Tennis URL | Proposed role |
| --- | --- | --- |
| Vote4Us | https://browsergames.cc/vote/244?code=bg-enEJr8YW | daily candidate |
| WebGameJp | https://webgame.jp/en/games/4010 | daily candidate; public listing verified at https://webgame.jp/games/4010; existing footer uses https://webgame.jp?voted=4010, do not treat as proof |
| BrowserGamesTop | https://browsergamestop.com/vote/tennis-legacy-rise-to-glory | daily candidate |
| BrowserMMORPG | https://browsermmorpg.com/game-tennis-legacy-%e2%80%93-rise-to-glory--2039 | daily candidate |
| Arena Top100 | https://www.arena-top100.com/index.php?a=in&u=bracko87 | daily candidate |
| Browser Game Radar | https://www.browsergameradar.com/vote/tennis-legacy-rise-to-glory | daily candidate |
| OnlineSportManagers | https://www.onlinesportmanagers.com/game-profile/tennis-239-tennis-legacy-rise-to-glory/ | optional; no reward or streak effect; five-day in-game confirmation display as cycling, not external eligibility |
| Web Game Charts | https://webgamecharts.com/vote/tennis-legacy-rise-to-glory | disabled pending published/eligible status |
| SlowDen | https://slowden.com/games/tennis-legacy-rise-to-glory/ | listing only, footer |
| Facebook | https://www.facebook.com/TennisLegacyGame | voluntary, no reward |
OnlineSportManagers official partnership docs https://www.onlinesportmanagers.com/partnership/ state monthly vote limit. Do not instruct users to vote again sooner than allowed. Five-day internal marker is not a voting permission.

## Reward parity — proposed unchanged from cycling
- One-time acceptance per permanent account; six daily sites planned, all required eligible sites completed per real UTC day.
- Day 2: 3 pending Coins; day 4: 3 more pending; day 7: 4 more and release all 10 Coins atomically. Repeat the 7-day cycle.
- Day 30 of uninterrupted streak: 45 total spendable Coins including prior 40, plus 10 days of limited Premium. Day 30 credits remaining 5 only. Reset both counters; repeat.
- Missing a day cancels pending Coins, resets streaks, preserves previously secured Coins. Admin suspension reason and audit trail, no automatic reversal of past secured rewards.
- Existing limited trial extends by 10 days; paid Premium queues a voucher to activate after paid access ends. No subscription creation, billing or monthly paid-plan Coin grants.
- Timer expiry 30 minutes, server time authoritative, daily deduplication, cross-account token rejection, no credit just for a click. Explicit confirmation and truthful user rules.
- Optional OnlineSportManagers confirmation is independent and never affects wallet, Premium or challenge.
- Activation, days 2/4/7/30, missed day/reset, reminder before UTC midnight; scheduled maintenance, localized notification codes, no duplicate deliveries.

## Tennis integration differences (source inspected)
- GameHeader.tsx owns header and uses useAuth/useCommerce; use the existing Tennis header and modal styling. Existing EarnCoinsDialog uses CPX; leave that flow untouched.
- Tennis user_wallets.coins_balance (bigint), lifetime_coins_earned, lifetime_coins_spent and coin_ledger fields amount, balance_after, entry_type, description, reference_id. Existing CPX reward receiver demonstrates row lock, ledger write and unique reference pattern. Do not call cycling apply_coin_delta or reuse its schema blindly.
- Tennis premium_memberships and tennis_premium_trials_v1 differ from cycling. useCommerce calls get_my_tennis_premium_trial_v1; backend Premium authorization must also recognize earned access, not only header state. Inspect actual current SQL and paid access semantics before designing vouchers. Protect welcome-trial rules, guest conversion, reserved launch trial, Stripe subscription and paid reward grants.
- useCommerce listens for tlg-coin-balance-changed and tlg-premium-status-changed; dispatch after successful reward updates. Keep status reads safe, avoid repeated financial writes.
- Eight locales: en, de, es, fr, it, pt, ru, sr (Tennis uses Portuguese, not Croatian). Add all UI and notification translations to existing locale infrastructure; no cycling copy.
- Tennis project only; no calls to cycling Supabase, no shared wallet or vote events. Use role-restricted SQL, RLS, idempotent settlement, account-level isolation, default-off rollout, server-derived user identity.
- No new paid preview database by default. Prefer local SQL fixtures and existing CI; any hosted cost needs separate explicit approval. Remove any temporary hosted test branch immediately after validation.
- Manual deployment only. Check workflows and Netlify linkage before merging; no automatic production publish from the feature branch.

## Step-by-step milestones
TVC-001 — Local-only interface and simulation. Create Tennis link registry, local-only fake reward model, header button, modal, consent, daily/30-day progress, optional rating, green check, countdown, mobile/desktop design, all locales. Unit tests for cycle math, duplicate, UTC boundary, reload, optional isolation. Owner approves localhost before next milestone.
TVC-002 — Provider rules and Tennis database contract. Verify links and provider eligibility; inspect live schema read-only if authorized; confirm wallet, Premium, notifications and admin contract. Prepare isolated migrations default off; no production writes.
TVC-003 — Server challenge engine and Coins. Account locks, dedupe, timer, enrollment, reward ledger with unique references, status restoration, RLS, feature switch. Test synthetic accounts and exact 7/30 day settlement; repeat and reset; no real rewards.
TVC-004 — Limited Premium. Implement entitlement/voucher lifecycle; ensure all backend authorization paths and useCommerce honor it. Test trial extension, paid queue, expiry, no invoices or double grants.
TVC-005 — Notifications and administration. Localized inbox messages, independent reminder/reset job, monitoring, audited suspension/reinstatement, duplicate protection; test access isolation.
TVC-006 — Full integration and acceptance. Test UI, authenticated endpoint, reload, expired intents, error recovery, account switching, desktop/mobile, all eight languages, guest protection, CPX and Stripe regressions. Confirm actual provider rules and roster; run production build and no-deploy CI. Obtain owner acceptance.
TVC-007 — Release. Install verified migrations with rollout off, verify existing wallet/Premium unchanged, deploy Tennis endpoint, merge only verified branch, owner manual Netlify publish, authenticated smoke test, controlled activation, verify ledger and monitor; rollback via feature flag. Clean any temporary test resources.

## Preparation checkpoint
TVC-001: owner tested localhost, confirmed the revised link navigation is better and accepted the design subject to lighter font weights. Start vote now uses an actual Tennis external link, with locally simulated confirmations and rewards. The preview is compile-time disabled in production and restricted to localhost in development. Lighter typography is scoped to the voting dialog; blue lines are unchanged. TVC-002 through TVC-007 remain required for live rewards. No Supabase writes, no paid resources, no production deployment.
