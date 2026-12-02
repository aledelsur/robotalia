# Research: Production error monitoring

All unknowns from the plan's Technical Context are settled here. Sources are the Sentry for Ruby
documentation and the Sidekiq wiki (Active Job and Error Handling pages), plus this repository's
current code.

## 1. Which service and which SDK

- **Decision**: Sentry (free tier), with `sentry-ruby`, `sentry-rails` and `sentry-sidekiq`.
- **Rationale**: It is the service the Trello card names, it has an official Ruby SDK that covers
  Rails and Sidekiq, and it emails the owner about a new problem on its own (FR-012).
- **Alternatives considered**: Honeybadger and Rollbar (same shape, no card asks for them);
  Rails' built-in error reporter alone (it reports nowhere by itself); logs only (the status quo).

## 2. Production only, and only when configured

- **Decision**: `enabled_environments = ["production"]`, and the DSN read from `SENTRY_DSN`. With no
  DSN the SDK does nothing, so the app runs as it does today (FR-009, FR-010).
- **Rationale**: Both settings are built into the SDK. The DSN reaches the containers as a Kamal
  secret, like `RAILS_MASTER_KEY`, and stays out of the repository.
- **Alternatives considered**: Rails credentials (changing it needs the master key); a plain `clear`
  env value (a DSN is a secret).

## 3. Keeping private data out: do not rely on defaults

- **Decision**: Turn every `data_collection` category off (the 7.x replacement for
  `send_default_pii`, which now only backfills it), set `breadcrumbs_logger = []`, and add a
  `before_send` hook that runs `Monitoring::EventScrubber`. The scrubber:
  - clears the message text of every exception and any top-level message (clarification: message
    text is never sent);
  - removes the request section and the user section;
  - removes Sidekiq job arguments from the event's contexts;
  - clears breadcrumbs, extra data and any other context the SDK added, and rebuilds the tags from an
    allow-list: `origin` (`web` or `job`) and `job` (the class name), worked out from the event's
    transaction name, because the SDK does not set them itself;
  - returns `nil` (drops the event) if anything raises while scrubbing.
- **Rationale**: Messages, SQL breadcrumbs, job arguments and request contents are where invented
  values would show up first, and defaults differ between SDK versions. A scrubber that works from
  an allow-list is the same on every version and has one place to test. Failing closed means a bug
  in the scrubber can lose a report but cannot leak one.
- **Alternatives considered**: Rely on `send_default_pii = false` alone (leaves messages and
  breadcrumbs); filter by pattern (strip numbers and quoted text): rejected by the clarification,
  because it can miss a value; the SDK's built-in data scrubbing on Sentry's servers (the data would
  already have left the app).

## 4. What counts as an error to report (FR-004)

- **Decision**: Keep the SDK's default exclusions (not found, routing errors and similar) and add
  `Ai::CapReached` and `Mt5Report::Parser::InvalidReport` to `excluded_exceptions`.
- **Rationale**: The jobs already rescue both and show the user a message, so they never reach the
  SDK today. Listing them means a later refactor that lets one escape does not start alerting.
  A failed sign-in is not an exception in the app, so it needs nothing.
- **Decision to review**: `Anthropic::Errors::APIError` is rescued by the two Claude jobs and shown
  to the user as "Claude could not be reached", so an Anthropic outage is **not** reported. This
  follows "only unexpected errors", but the owner may want an alert for it. It is a one-line change
  later, so it is not worth a question now.

## 5. Reporting a job only after its last retry (FR-002, clarification)

- **Decision**: `config.sidekiq.report_after_job_retries = true`. The SDK then stays silent while a
  job is retried and reports when the retry count reaches the job's limit. A job with retries turned
  off is reported at once.
- **Rationale**: It is the SDK's own switch for exactly this behaviour. Sentry skips its generic
  Active Job reporting when the Sidekiq integration is installed, so one failure gives one event.
- **Alternatives considered**: Report every attempt (floods the owner; rejected by the
  clarification); report from inside each job with `Sentry.capture_exception` (every job repeats the
  logic, and the retry window still needs handling).

## 6. A finding about today's jobs

- **Observation**: `ChatAnswerJob` and `PerformanceAnalysisJob` say they are "never retried", but
  they re-raise unexpected errors, and Sidekiq retries a job that raises (25 times by default). Each
  retry returns at once, because the record is no longer `queued?`, so the retry "succeeds" and the
  error would never be reported under "only after the last retry".
- **Decision**: Give these two jobs `sidekiq_options retry: false`, which is what their comments
  already promise, so a failure is reported at once and no paid call is repeated. Give
  `ImportAccountReportJob` `retry: 2`: the import is idempotent by ticket, so a retry is safe, and
  two retries mean a real failure is reported within a few minutes (SC-002), not after the default
  25 retries over about three weeks.
- **Rationale**: This is the spec's "how many retries a job has is decided in the plan". Sidekiq
  supports per-class options on Active Job classes (Sidekiq wiki, Active Job page).
- **Confirmed while implementing**: `sidekiq_options` takes effect on these Active Job classes under
  Sidekiq 8.1.7. The job specs read the queued payload's `"retry"` value (before the change it was
  `true` for all three jobs), so the fallback to `Sidekiq.default_job_options` was not needed.

## 7. Notifying the owner (FR-012)

- **Decision**: Use Sentry's default alert for a new issue, which emails the project's members. This
  is set up in the Sentry project, not in code, and is checked once in the quickstart.
- **Rationale**: The spec rules out building notifications into the app.

## 8. Environment tag (FR-013)

- **Decision**: Leave `environment` at its default, the Rails environment, and test that a report
  carries it.
- **Rationale**: Nothing to build. The assumption about a single environment is not in conflict:
  the tag will always read "production".

## 9. Proving it without a network (FR-009, SC-004, SC-005)

- **Decision**: Specs use the SDK's in-memory dummy transport to read the events that would be sent,
  and a transport that raises to show a failing service changes nothing for the request or the job.
- **Rationale**: No DSN, network or account is needed, and the real scrubber is exercised on real
  events built by the SDK.
