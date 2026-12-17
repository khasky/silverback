---
description: "Designing or evolving an HTTP API for external clients."
trigger: model_decision
---

# Public API design

Read this when designing or evolving an HTTP API that external clients consume: versioning, pagination, idempotency, concurrency, deprecation. Pairs with `rules/api-contracts.md` (schemas and generated clients).

- Follow the published versioning strategy. Test compatibility with existing clients before treating a change as additive. Give incompatible changes a migration path.
- Publish a breaking-vs-non-breaking taxonomy so consumers know what's safe: adding a field or optional param is non-breaking; removing/renaming a field, tightening validation, or changing a type is breaking.
- Evolve by layering, never by forced migration: a redesigned abstraction ships as a new version or resource beside the old one, and existing integrations keep working until their owners move — migration is announced through the deprecation lifecycle below, never imposed by an in-place change.
- Paginate with opaque cursors, not offset: base64url-encode the `(sort_key, id)` tuple over a covering index — stable under concurrent inserts, no skipped or duplicated rows. Return a `{ object: "list", data, has_more, next_cursor }` envelope.
- For retryable mutations scope the idempotency key to the caller and operation. Atomically claim it with a request fingerprint, reject conflicting reuse and document in-flight behavior and expiry. Reconcile uncertain outcomes before repeating side effects, even after a 5xx.
- Use a strong ETag for `If-Match` and check it atomically with the write. A failed precondition normally returns 412. `If-None-Match` uses weak comparison and a match on GET or HEAD returns 304 (RFC 9110 sections 13.1.1–2).
- Use `no-store` for sensitive responses and `private` when only private caches may store a response. Explicitly define shared cache eligibility, freshness, invalidation and `Vary` for negotiated representations (RFC 9111).
- Stable error envelope across the whole API (RFC 9457 `type`/`title`/`status`/`detail`, or a `{ code, message, request_id }` shape) parsed by one shared client helper (`rules/api-contracts.md`).
- Document quota scope, units and header semantics. Include `Retry-After` on 429 when a reliable wait is known. Match the limiter to the protected resource (`rules/rate-limiting.md`).
- Deprecation lifecycle by header: `Deprecation` + `Sunset` + `Link rel="successor-version"`, a minimum removal window (commonly 12 months), then `410 Gone`. Announce; don't silently break.
- Authentication and scopes are part of the published contract: name the scheme (API key, OAuth 2 bearer, mTLS), define scopes as verbs over resource families, and on denial return 403 naming the scope that was missing. A credential that can do everything is not a scope model (`rules/backend-security.md`).
- Outbound webhooks are a public surface of this API, not an implementation detail — subscription management, signed payloads, redelivery, and payload versioning carry the same contract discipline as endpoints (`rules/messaging.md`).
- Use stable identifiers. Include a discriminator where clients must distinguish variants. Enforce authorization independently of identifier format.
- Work that outlives the request returns 202 with an operation resource the client polls (a status URL in the response, a `Retry-After` hint) until it reaches a terminal state, in the same envelope, id scheme and error shape as every other resource. One operations endpoint serves the whole API: no bespoke status shape per feature, and no connection held open in hope.
- A new custom header or parameter gets a plain, specific name without an `X-` prefix (RFC 6648): the prefix never comes off once a client depends on it. Existing `X-` names stay as they are.
