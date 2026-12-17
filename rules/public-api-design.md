---
description: "Designing or evolving APIs, schemas, generated clients or contract packages."
trigger: model_decision
---

# Public API design

Read this when the task involves designing or evolving APIs, schemas, generated clients or contract packages.

- Follow the published versioning strategy. Test compatibility with existing clients before treating a change as additive. Give incompatible changes a migration path.
- Publish a breaking-vs-non-breaking taxonomy so consumers know what's safe: adding a field or optional param is non-breaking; removing/renaming a field, tightening validation, or changing a type is breaking.
- Evolve by layering, never by forced migration: a redesigned abstraction ships as a new version or resource beside the old one, and existing integrations keep working until their owners move — migration is announced through the deprecation lifecycle below, never imposed by an in-place change.
- Paginate with opaque cursors, not offset: base64url-encode the `(sort_key, id)` tuple over a covering index — stable under concurrent inserts, no skipped or duplicated rows. Return a `{ object: "list", data, has_more, next_cursor }` envelope.
- For retryable mutations scope the idempotency key to the caller and operation. Atomically claim it with a request fingerprint, reject conflicting reuse and document in-flight behavior and expiry. Reconcile uncertain outcomes before repeating side effects, even after a 5xx.
- Use a strong ETag for `If-Match` and check it atomically with the write. A failed precondition normally returns 412. `If-None-Match` uses weak comparison and a match on GET or HEAD returns 304 (RFC 9110 sections 13.1.1–2).
- Use `no-store` for sensitive responses and `private` when only private caches may store a response. Explicitly define shared cache eligibility, freshness, invalidation and `Vary` for negotiated representations (RFC 9111).
- Stable error envelope across the whole API (RFC 9457 `type`/`title`/`status`/`detail`, or a `{ code, message, request_id }` shape) parsed by one shared client helper.
- Document quota scope, units and header semantics. Include `Retry-After` on 429 when a reliable wait is known. Match the limiter to the protected resource (`rules/rate-limiting.md`).
- Deprecation lifecycle by header: `Deprecation` + `Sunset` + `Link rel="successor-version"`, a minimum removal window (commonly 12 months), then `410 Gone`. Announce; don't silently break.
- Authentication and scopes are part of the published contract: name the scheme (API key, OAuth 2 bearer, mTLS), define scopes as verbs over resource families, and on denial return 403 naming the scope that was missing. A credential that can do everything is not a scope model (`rules/backend-security.md`).
- Outbound webhooks are a public surface of this API, not an implementation detail — subscription management, signed payloads, redelivery, and payload versioning carry the same contract discipline as endpoints (`rules/messaging.md`).
- Use stable identifiers. Include a discriminator where clients must distinguish variants. Enforce authorization independently of identifier format.
- Work that outlives the request returns 202 with an operation resource the client polls (a status URL in the response, a `Retry-After` hint) until it reaches a terminal state, in the same envelope, id scheme and error shape as every other resource. One operations endpoint serves the whole API: no bespoke status shape per feature, and no connection held open in hope.
- A new custom header or parameter gets a plain, specific name without an `X-` prefix (RFC 6648): the prefix never comes off once a client depends on it. Existing `X-` names stay as they are.

## Machine-readable contracts

- Identify the authoritative input. In a spec-first project edit the schema, in a code-first project edit the typed declarations. Regenerate derived artifacts through the project's build.
- Before hand-writing a DTO or request/response type, look for an existing contract package or your ecosystem's schema-to-client generator; duplicating shapes by hand is how client and server drift.
- Schema change → regenerate in the same change and fix all consumers; a stale generated client compiles but lies.
- Generated output is deterministic: sorted keys and ids, no timestamps, absolute paths or machine names, so regenerating unchanged input is a byte-identical no-op. CI regenerates and fails on `git diff --exit-code`; a diff there is a generator defect or a stale commit, never churn to commit.
- The error envelope is part of the contract: clients parse the documented shape (`code`, `message`, `request_id`) in one shared helper, not per endpoint — parsing it in several places is how the shape drifts.
- Check the exported schema against the running service, including errors, optional fields and serialization. Fail CI on drift from tracked generated files.
- The response shape is part of the contract: define and serialize responses through the schema so undocumented internal fields never ship (`rules/backend-security.md`).
- gRPC/protobuf and GraphQL SDL are contracts under the same rules: the schema file is the source of truth, clients are generated, and a field removal or type change is a public API change.
- Gate breaking changes mechanically: run a schema diff in CI against the released spec (`buf breaking` for protobuf, oasdiff for OpenAPI) and fail the build on a breaking diff unless the version bumps.
- With two or more independent consumers, add consumer-driven contract tests (Pact or a schema-based equivalent): provider CI verifies recorded consumer expectations, catching removals consumers actually rely on before deploy orders collide.
- Contract changes are public API changes — the core "Ask first" rule applies.
