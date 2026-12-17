---
description: "Queues, event streams, webhooks, cron and batch jobs."
trigger: model_decision
---

# Events, queues, and webhooks

Read this when the task involves queues, event streams, webhooks, cron and batch jobs.

- When a database write and a message must succeed together, use a transactional outbox or equivalent atomic mechanism. A publish-only request can await durable broker acceptance directly.
- Claim outbox records atomically, publish with a stable event ID and mark dispatched after broker acknowledgement. A crash between acknowledgement and marking can still produce duplicates.
- Check the broker's delivery guarantees. For redelivery, atomically record a stable event ID with its local effects and acknowledge after commit. Use downstream idempotency for remote effects. Test a crash before acknowledgement.
- Consumer retry policy: bounded attempts, exponential backoff with jitter, throw to trigger retry; after max attempts move the message to a dead-letter queue and record why.
- Persist one row per delivery attempt for visibility.
- Coordinate consumer retries with SDK and outbound retries (`rules/resilience.md`) so nested retries stay within the total budget.
- Classify failures by contract. Retry transient failures only when safe. Quarantine invalid messages with a redacted reason and a controlled replay path.
- An event is a past-tense fact that any number of consumers, or none, may handle (`OrderPlaced`); a command asks one owner to act (`SendInvoice`) and needs that owner to exist and succeed. Decide which one a message is before naming it: a command broadcast as an event has nothing enforcing that anyone handled it.
- Verify inbound webhooks using the provider's signed bytes and replay rules. Acknowledge after durable acceptance, process asynchronously and check the provider's actual retry policy (`rules/payments.md`).
- Outbound webhooks you send: sign `${timestamp}.${rawBody}` with HMAC and ship timestamp and signature together in one header, constant-time compare on receipt, reveal the signing secret exactly once, and expose the delivery/retry log to the subscriber.
- Message payloads are versioned objects with a type discriminator, not bare values — a new field can't break existing consumers.
- A subscriber gets its own dedicated connection: in brokers where a subscribed connection can't issue normal commands (e.g. Redis pub/sub — duplicate the client), sharing one connection deadlocks the app. Guard the message parse and drop malformed messages instead of crashing the consume loop (pub/sub has no dead-letter queue; a queue consumer sends them there, as above).
- Ordering isn't guaranteed across partitions/consumers. If order matters, key by entity and process one key serially, or carry a sequence number the consumer checks.
- Test duplicate delivery and reordering separately. Guard snapshot updates with a source version. For deltas detect gaps and replay or reconcile missing changes before advancing the version.

## Scheduled and batch jobs

- N replicas run N copies of an in-process schedule: single execution needs an external guarantee — the platform's singleton scheduler (e.g. one CronJob, one beat process) or a lock in shared storage, never a per-instance timer.
- A job lock is a lease with a TTL plus a fencing check, not a boolean: a crashed holder must not block the next run forever, and an expired holder must not land its write after a new holder started (`rules/resilience.md` fencing tokens).
- Overlap policy is explicit: a run that outlives its interval either skips the next tick, queues it, or kills the predecessor — pick one; running both concurrently corrupts shared state.
- Every job is an idempotent rerun: partial completion plus restart must converge — process in checkpointed batches keyed by stable ids and resume from the checkpoint, not from zero.
- Missed runs are a decision, not a scheduler default: after downtime either catch up (bounded, oldest first) or skip to now — the wrong implicit choice double-bills or double-mails.
- Schedule in UTC unless the task is inherently local-time; a local-timezone cron fires twice or zero times across DST transitions — when local time matters, use a DST-aware scheduler, not a fixed offset.
- Every job sets a hard deadline via the runner's timeout and reports terminal status — a hung job holding its lock is a silent outage of everything downstream of its schedule. A failing job also has a retry limit: one without it is a restart loop that floods logs and bills.
- Alert on absence, not only failure: a job that stopped being scheduled emits no error — track last-success age and alert when it exceeds the interval (`rules/observability.md`).
- Backfills are production writes at batch speed: throttle on replication lag and rate limits, reuse the live path's idempotency keys, and announce them like a deploy (`rules/database.md`).
