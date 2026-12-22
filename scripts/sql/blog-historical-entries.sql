begin;
-- Historical milestones grouped by repository commit date; release versions require separate deployment evidence.
insert into public.tl_blog_entries(update_number,published_at,title,body) values
(1,'2026-12-02 23:59:00+00','Career dashboard improvements','Tour match results now link to match details and show recorded set scores.
Desktop results use a compact single-row layout.
Equipment condition and Private Life assets are easier to review on the dashboard.'),
(2,'2026-12-04 23:59:00+00','Live coaching, scouting and doubles','Scheduled tactics and analyst scouting remain visible after the preparation deadline.
Doubles received independent results, statistics and replay views.
The game manual explains live singles coaching and tactical trade-offs in eight languages.'),
(3,'2026-12-10 23:59:00+00','Match access, travel and player support','The live scoreboard identifies the current server, including tie-break rotation.
Dashboard match links open the live match directly.
Idle calendar days display the direct travel destination.
The Game Support inbox provides bug resolution feedback and reopening options.'),
(4,'2026-12-11 23:59:00+00','Unified singles and doubles schedule','The overview selects upcoming tournaments and matches across both disciplines.
Calendar days distinguish singles, doubles and combined activities.
Doubles information includes the partner, draw, prize pool and points.
Next-match cards include game date and court information.'),
(5,'2026-12-14 23:59:00+00','Results, notifications and dashboard refinement','The latest completed singles or doubles match shows the recorded score from the player''s perspective.
Doubles result links open the exact match, with individual opponent country flags.
Rescheduling notifications explain the previous and new match slots.
The shared game clock and footer remain accessible across dashboard pages.
Registration and notification interfaces received usability improvements.')
on conflict (update_number) do nothing;
insert into public.tl_blog_entries(update_number,published_at,title,body) values
(6,'2026-12-16 23:59:00+00','Rankings and financial reliability','Rankings open at your own position by default.
Decorative accent strips were removed to simplify the interface.
Tax collection was adjusted to defer unfunded periods and avoid duplicate collection on retry.'),
(7,'2026-12-20 23:59:00+00','Premium options and studio messages','A six-month Premium membership option was prepared, including localized billing information.
The player inbox gained read-only official studio messages.
Holiday checkout and promotional pricing were prepared with server-side validation.'),
(8,'2026-12-21 23:59:00+00','Holiday campaign preparations','The Christmas and New Year campaign interface was prepared for the December 24 to January 2 offer period.
The campaign includes a responsive announcement and a shortcut to the offers.
Notification typography was aligned with the compact dashboard design.
National competition deadline scheduling received additional safeguards.')
on conflict (update_number) do nothing;
commit;
