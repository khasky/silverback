---
description: "Integrating a payment provider."
trigger: model_decision
---

# Payments and checkout

Read this when integrating any payment provider: checkout, webhooks, fulfillment, refunds, subscriptions.

- Never trust client-sent prices, currencies, or totals: the client sends product ids and quantities; the server re-derives every line item and amount from the canonical database/catalog before creating the payment session.
- Verify webhook signatures against the raw, unparsed request body with the provider SDK; reject (400) if the signature header is missing or invalid. A parsed then re-serialized body fails verification. The general inbound-webhook contract — replay window, fast 2xx, async work — is in `rules/messaging.md`; repeated here because the payment path is where getting it wrong costs money.
- Authorize fulfillment from verified server-side payment state. Check merchant, order, amount, currency and payment status, including delayed settlement. A browser redirect alone proves nothing.
- Deduplicate event IDs and atomically claim each business fulfillment with a unique order or payment key. Separate events can represent the same purchase. Make downstream effects idempotent too.
- Read idempotency and fulfillment state from the primary database, never a replica: replica lag means a redelivered event doesn't find the just-written record and fulfills twice — the classic double-charge mechanism (`rules/database.md` read-your-own-write rule).
- Reject invalid signatures. Return success after durable acceptance and track processing failures independently. Check provider retry semantics for every non-success response.
- Do all order writes (order, line items, stock decrement, cart clear) in one transaction; run side-effects (confirmation email, analytics) after commit, best-effort, catching their errors so they never roll back a paid order.
- Validate a positive quantity and reserve stock atomically with `UPDATE ... SET stock = stock - :qty WHERE id = :id AND stock >= :qty`. Require exactly one affected row or roll back. Test competing purchases of the last item.
- Send the provider's idempotency key on create calls (charge, refund, session) so a retried request can't double-charge.
- Money is integer minor units end to end — never a float (rounding drift), never a locale-formatted string (parse ambiguity). Round once, at a documented point, and take the currency's exponent from the provider instead of assuming two decimals (JPY has none, KWD has three).
- Refunds, disputes, and chargebacks are first-class flows, not error handling: each gets its own webhook, its own idempotent handler, and an explicit decision about what it does to fulfillment — revoke access, restock, or neither.
- Subscriptions add a lifecycle the one-off flow lacks: trial ending, renewal, proration on plan change, payment failure and dunning, cancel-at-period-end versus cancel-now. Derive entitlement from the provider's current subscription state, never from the last event this service happened to receive.
- Reconcile against the provider's own reports on a schedule — paid-but-unfulfilled and fulfilled-but-unpaid are both silent failures until the two ledgers are compared.
- Rate-limit checkout initiation per client so an attacker can't run up provider API cost or spam sessions.
- Never store raw card data (PCI-DSS scope); keep the provider's secret API key and webhook signing secret server-only and out of the client bundle and any tracked file (`rules/backend-security.md`).
