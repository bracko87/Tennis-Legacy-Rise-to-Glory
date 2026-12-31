# Local tournament expansion visual review

Run from the existing detached test worktree (Windows CMD):

```bat
cd /d "%USERPROFILE%\Desktop\Tennis-Expansion70-Test"
git fetch origin review/lower-tier-70-tournament-expansion && git checkout --detach FETCH_HEAD && node experiments\lower-tier-70-tournament-expansion\preview.mjs --test && node experiments\lower-tier-70-tournament-expansion\preview-test.mjs && node experiments\lower-tier-70-tournament-expansion\preview.mjs
```

Open http://127.0.0.1:5187/ and click Enter demo. No npm install, Docker, credentials, database or production connection. Ctrl+C stops the preview. Node 18+ required.

This is an isolated read-only visual preview using the actual repository calendar/detail CSS and corresponding calendar and detail markup, not the complete authenticated React game. Only expansion events are shown, with season/world/month/category/search controls and detail navigation. The local demo session is browser session storage, not real authentication. Prize and draw data are a frozen read-only snapshot of the exact category payout templates; registration dates are projections based on the existing game timeline formula, the Season 1 group wave snapshot, and expansion events. Season 2 assumes legacy calendar recurrence. No player applications, simulation, or finance processing. Logos are placeholders.

Validation: model self-test passed 35/70 unique events by season, both worlds, 210 timeline projections; client DOM-stub tests passed demo session, filters, details, payouts, back, logout. Native HTTP test returned 200 with a restrictive CSP, rejected unknown path (404) and POST (405). Actual browser rendering not verified in the execution environment because the available Chromium wrapper lacks its executable. User can visually inspect via localhost. No production modification or deployment.
