---
description: "Logging, health checks, metrics, alerts, shutdown, env config."
trigger: model_decision
---

# Observability and runtime config

Read this when adding logging, health checks, metrics, alerts, graceful shutdown, or environment configuration to a running service.

- Validate all environment variables at boot against a schema; fail loud listing every missing/invalid key, then expose a typed, cached config object. No raw environment reads scattered through the code, no silent default for anything that matters.
- Separate liveness (can the process make progress?) from readiness (can it serve traffic?). Use readiness to route traffic and liveness for restart decisions. A slow start may need a startup probe. Keep dependency details private.
- Structured logs (JSON) to stdout only — the destination is deployment config, never a hardcoded file transport. One log line per request: method, route, status, latency.
- Redaction list on the logger, not per call-site: `authorization`, `cookie`, `x-api-key`, `idempotency-key`, and any `*.password`/`*.token`/`*.secret` field. Treat anything logged as retained and possibly shipped off-host.
- Validate incoming trace headers and bound their length. Generate local identifiers at untrusted boundaries and correlate accepted upstream IDs separately. Never authorize from trace data.
- Metrics: RED per route — request Rate, Error count, Duration histogram — emitted from one response hook, plus default process metrics. Keep `/metrics` off the public rate-limit, so the scraper is never throttled into gaps, and out of API docs, where it would read as a public contract.
- Metric labels are a cardinality budget: never label with a user id, tenant id, request id, or raw path — every distinct combination is a stored time series, and one unbounded label is how a metrics bill and an OOM arrive together. Use route templates (`/users/:id`), not concrete URLs.
- Tracing is spans plus propagation, not a library import: accept `traceparent` inbound, open a span per unit of work, and inject the context into every outbound call, queue message, and scheduled job. A trace that stops at the process boundary answers nothing about a distributed failure — carry the request's correlation id as the trace id so logs and spans join on one key.
- Define the SLO before the alert: a target on a user-visible symptom (availability, a latency percentile), an error budget derived from it, and alerts on budget burn rate rather than a single breached threshold. An alert nobody can act on gets deleted, not tuned down.
- Every alert that can page or notify links to a runbook entry stating what it means, how bad it is, and the first actions to take; without one, the responder reconstructs that at the worst moment.
- Log volume is a decision with a price: sample high-volume success paths, keep errors and security events unsampled, and state a retention window per class. Debug level left on in production is a bill and a PII exposure, not a diagnostic strategy.
- Graceful shutdown on `SIGTERM`/`SIGINT`: stop accepting new work (close the HTTP server), let in-flight requests drain under a timeout, flush telemetry, then close pools, queue consumers, and cache connections in parallel — tolerating individual close failures rather than aborting the shutdown on the first one — then exit. Workers close consumers before the connection.
- The process receives the termination signal itself: a shell wrapper or an init that does not forward signals swallows it, and every stop becomes a hang followed by a kill that orphans child processes.
- Set an explicit shutdown deadline; if drain exceeds it, force-exit rather than hang the orchestrator's termination grace period.
- Gate readiness only on capabilities required to serve traffic safely. Use bounded, low-cost checks and account for startup and recovery delays.
- An optional dependency outage should degrade only affected operations. Test shared outages so probes do not trigger a fleet-wide restart.
- Field names follow one canonical schema across every service (pick ECS or OCSF and document the choice) so events from different components join on the same keys during an incident. A per-service field naming convention makes correlation manual work.
- Log the security-relevant events explicitly: authentication failure, authorization denial, privilege or role change, admin and impersonation actions, and credential rotation. Their absence is itself a finding after an incident — you cannot reconstruct what was never recorded (`rules/incident-response.md`).
- Triage a "it's slow" report by measurement before reading code: per resource — CPU, memory, disk, network — check utilization, saturation, and errors (the USE method) before opening a file. On Linux that first pass is `uptime`, `dmesg -T | tail`, `vmstat 1`, `mpstat -P ALL 1`, `pidstat 1`, `iostat -xz 1`, `free -m`, `sar -n DEV 1`, `top`; on other platforms use the equivalent per-resource tools. A performance claim with no number attached is a hypothesis, not a finding (core Verification gate).
- Prefer one structured completion event per request with a route template, latency, outcome and trace ID. Include actor or tenant identifiers only where authorized and necessary.
