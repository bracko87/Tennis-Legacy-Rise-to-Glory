# Tennis Legacy blog release workflow

Before first frontend deployment, install the four tested SQL files in order in the intended Tennis Legacy database: `blog-read-tracking.sql`, `blog-historical-entries.sql`, `blog-historical-versions.sql`, `blog-historical-translations.sql`. These are one-time installation scripts, not rerunnable migrations. Check for existing objects first. Run `blog-regression-test.sql` immediately afterwards. Run `blog-account-regression-test.sql` only in the isolated local database with the nine original entries. Never run its synthetic account fixtures in production.

Historical dates and build ranges describe audited Git history, not verified Netlify deployment dates. The launch predates the audited version baseline. Do not assign a separate blog version.

For each future published game update, prepare an entry with a unique next update_number, verified game build/version, publication timestamp, English title and multiline body, and translations for de, fr, es, it, pt, ru, sr. Publish only after verifying the corresponding deployment. Insert as an authorized database administrator in a transaction; do not overwrite existing entries or clear read records. Confirm the new row and translations, and verify unread count on a test account. Existing read records remain unchanged.

Do not commit generated public/blog-preview-data.json. Before merging, rebuild the final candidate and inspect the diff against current main. Deploy together with the scheduled Netlify release; verify blog navigation and unread badge after deployment.
