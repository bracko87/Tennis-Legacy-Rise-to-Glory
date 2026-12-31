# Expansion 70 — native calendar private acceptance (2026-12-31)

**Private review complete; production installation not approved or performed.** The review branch is public source code, not a deployed preview. No hosted database, player account, Supabase API or Netlify deployment was accessed for these tests.

## Reproducible local preview

From the repository root with its existing npm dependencies installed:

    node experiments/lower-tier-70-tournament-expansion/native-preview-server.mjs

Open http://127.0.0.1:5188/. The server binds to loopback only, serves a fixed asset allowlist and rejects writes and unexpected Host headers. The browser CSP disallows all network connections. No .env file or real credentials are needed. Stop with Ctrl+C.

Unlike the earlier standalone HTML preview, this entry point bundles the repository's actual Calendar.tsx, TabbedModulePage.tsx, competition calendar functions, English locale and tournament styles with build-time fixture stubs. The fixtures are the existing 70-event manifest, tier templates and frozen wave snapshot. Only proposed expansion events are shown, not the legacy calendar. Authentication, personalized data, paid modules, travel and watchlist changes are deliberately disabled. Country flags are local emoji. Tournament links use the real Calendar.tsx navigation and a read-only React details viewer; it is not the full authenticated tournament detail page. Projected statuses and dates are not live sporting state, and logos are not included. No changes were made to the production React source or application entry point.

The season selector shows 35 recurring expansion events for Season 1 and all 70 for Season 2, **per world**. The first 35 recur in Season 2 and later. ATP/WTA are separate competitions, not additional geographic tournaments.

## Acceptance evidence (fresh runs in the local workspace)

| Test | Result |
| --- | --- |
| Native calendar adapter | PASS: 52 weeks; manifest month and month-week alignment; 210 rows across both worlds/seasons; unique preview IDs; closed writes |
| Standalone preview model | PASS: 70 unique locations, 35/70 events, 210 registration timelines and 3 tier templates |
| Standalone preview client | PASS: DOM-stub demo, filters, details, payouts and back |
| Actual React native preview build | PASS: actual Calendar.tsx and TabbedModulePage.tsx present; live auth/client/layout and @supabase absent |
| Chromium browser acceptance | PASS: 48 monthly selections and 210 rendered rows; ATP/WTA x S1/S2 details/back; all 3 category payout tables; six projected registration dates; 390px mobile layout; no external requests or JS errors; rejected POST and .env |
| Visual review | PASS: desktop 1440px, mobile 390px, Challenger detail; preview-only mobile month grid wraps all 12 months |
| Native PostgreSQL 17.12 | PASS: fresh local reduced fixture, combined SQL, calendar parity/drift guards, 35/70/70/70 seasons 1–4, no duplicate generation, maintenance gate, rollback 3 original series and 1 edition |
| Normal app build | PASS: npm run build on full review history, compile only; no deploy |
| Portuguese coverage, preferences locales, SEO | PASS (SEO run after build) |

Combined SQL was run against a disposable PostgreSQL 17.12 server bound to 127.0.0.1, database tennis_expansion70_test. Existing SQL was not modified; psql include directives were expanded by the local runner and sent as SQL via a local client. The expanded verifier returned source 632 editions/648 slots/1264 competitions, target 667 editions/683 slots/1334 competitions, 52 weeks, 10 categories, zero discrepancies. No real player, match or finance data was included. The SQL fixture is synthetic and cannot establish production performance or full-career transition correctness.

Optional developer test commands:

    node experiments/lower-tier-70-tournament-expansion/native-calendar-adapter.test.mjs
    node experiments/lower-tier-70-tournament-expansion/preview.mjs --test
    node experiments/lower-tier-70-tournament-expansion/preview-test.mjs
    node experiments/lower-tier-70-tournament-expansion/native-preview-server.mjs --test
    node experiments/lower-tier-70-tournament-expansion/native-preview-browser.test.mjs

The last command requires Playwright with a local Chromium executable installed separately (or PLAYWRIGHT_MODULE and CHROMIUM_MODULE paths for a local Playwright-compatible runtime). No new application dependency is introduced. PREVIEW_SCREENSHOT_DIR optionally records screenshots to an existing local directory.

## Release gate — no deployment

The private review ticket is ready for owner review. Keep the existing guarded SQL scripts review-only and inactive. No main merge, migration installation, live activation, or Netlify change is included.

Before any future live installation: recheck the newest main and live calendar/function fingerprints (read-only), game clock and baseline counts, compare proposed city identities, verify the existing full season migration/backup-recovery and finance gates, build the exact approved transactional migration and rollback, and obtain explicit owner approval. Do not remove the private database guards from these review files. A separate verified activation step and live read-only follow-up is necessary. See PRIVATE_REGRESSION.md for the independent season-transition limitations.
