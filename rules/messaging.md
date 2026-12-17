---
description: "Queues, event streams, pub/sub, webhooks."
trigger: model_decision
---

# Events, queues, and webhooks

Read this when building async messaging: message queues, event streams, pub/sub, or inbound/outbound webhooks.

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
