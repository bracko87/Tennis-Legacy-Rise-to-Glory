# Account inactivity v1

Approved real-time thresholds: 15 and 30 days reminder, 45 and 55 days deletion warning, 60 days deletion eligibility. Existing 30-day national association policy remains unchanged except enabled Auto Manager accounts are exempt. Guest lifecycle unchanged.

Production already contains private.tennis_account_inactivity_v1, private.tennis_inactivity_email_queue_v1 and private.queue_tennis_inactivity_emails_v1, plus the national association exemption. Capture exact definitions into reviewed migrations before merging.

Dispatcher contract: separate edge function using existing Tennis email relay, authenticated cron token, service-role-only RPCs, atomic claim with lease, recheck current activity reference and Auto Manager membership immediately before delivery, stable idempotency key per queue ID, bounded retries and audit of provider acceptance. Cancel obsolete reminders. Never send a deletion warning with an inaccurate remaining time. No production dispatch until relay authorization and isolated delivery tests pass.

Deletion remains disabled until historical sporting and financial dependencies, active subscriptions, session revocation, warning delivery and grace periods are validated. Never delete an enabled managed account. Do not reuse guest erasure without isolated fixture proof. Require fresh eligibility check at execution. No automatic deletion on rollout until users receive adequate notice.

Current status: review only; dispatcher and deletion implementation pending. No production activation authorized by this document.
