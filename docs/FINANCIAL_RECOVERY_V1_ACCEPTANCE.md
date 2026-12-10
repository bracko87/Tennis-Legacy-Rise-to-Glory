# Financial Recovery & Bankruptcy V1 — candidate
Status: draft, **disabled**. Do not merge or deploy before isolated acceptance tests. Production salary guard is a separate applied migration.

Approved: three lifetime $10,000 emergency loans, 25% interest, five weekly $2,500 installments, forced liquidation at 80%, nonnegative cash, continued career, all recovery codes non-taxable, guest support, required localized notifications. One installment per loan per scheduled game week. Candidate rent = 1% of country apartment base per game month (minimum $600); recovery reserve = $2,500; require balance tuning approval during tests. No voluntary purchase issues a loan.

Implemented candidate: private state, loan and debt tables, explicit non-taxable ledger classification and constraint, salary-triggered rescue, private asset and investment liquidation, contract closure, rental accrual, residual loan debt processing, notification catalog, owner-scoped finance RPC. Existing pending salary records remain owed rather than falsely paid. All private mutations must run under trusted server credentials, not browser RPCs.

Release blockers:
- Integrate mandatory travel, hotel, tax, relocation and private-life running costs with the recovery pipeline; explicitly model unpaid obligations without falsely marking payment complete. Existing finance posting callers expect transaction IDs. Do not just globally enable overdrafts or treat pending as posted.
- Implement complete liquidation settlement priority and dedicated bankruptcy salary settlement, residual debt for other obligations, purchase/debt guard, reserve balancing, repayment cadence and warning-before-due semantics. Validate starter-home/no-premium and relocation/travel-plan paths; no auto-regrant or duplicate sale. Verify investment quote freshness and forced sale history.
- Complete email delivery for critical events, dashboard banner, private-life rent display, notification preference/inbox unread and Game Control Center/manual coverage.
- Run database migration on a disposable test instance, not live player accounts. Test concurrency, repeat execution, guest conversion, all eight locales, rollback after failed asset sale, zero/insufficient proceeds, two overdue wages, five installments, third-loan warning, fourth uncovered obligation, rental cessation, taxes and other ordinary finance categories, actual cron/telemetry, permissions and privacy.
- Do not activate production until all cases pass. New financial recovery is deliberately not scheduled or enabled by this migration.

The production salary patch remains independently deployable.
