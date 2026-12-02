# Implementation Plan: Production error monitoring

**Branch**: `trello_26_sentry-monitoring` | **Date**: 2026-12-02 | **Spec**: [spec.md](spec.md)

**Input**: Feature specification from `/specs/trello_26_sentry-monitoring/spec.md`

## Summary

Report unexpected production errors from the web app and from Sidekiq jobs to Sentry (free tier),
and make sure nothing private leaves the app. Three small parts:

1. **Wiring**: the official Sentry gems for Ruby, Rails and Sidekiq, configured in one initializer.
   Reporting is on in production only, and only when `SENTRY_DSN` is set.
2. **Scrubbing**: a small service object, `Monitoring::EventScrubber`, runs on every event just
   before it is sent. It removes everything the spec forbids and drops the event if scrubbing fails.
   The SDK's own defaults are not trusted for privacy: the scrubber is the guarantee.
3. **Job retries**: a job is reported only after its last retry fails. The two paid Claude jobs
   get no Sidekiq retries, and the import job gets two.

## Technical Context

**Language/Version**: Ruby 3.4.13, Rails 8.1.4

**Primary Dependencies**: `sentry-ruby`, `sentry-rails` and `sentry-sidekiq` 7.3.0 (the newest
release when this was built; it installs with Rails 8.1.4 and with Sidekiq 8.1.7, which is already
in use through ActiveJob).

**Storage**: N/A. No table, no migration. Nothing is stored in the app.

**Testing**: RSpec with the SDK's in-memory test transport. No network and no DSN in the suite.

**Target Platform**: The existing Kamal 2 deploy (web and Sidekiq containers). `SENTRY_DSN` is added
as a Kamal secret.

**Project Type**: Rails web application (existing).

**Performance Goals**: None added. The SDK sends events on a background thread; SC-004 is
verified with a transport that fails.

**Constraints**: Public repository: the DSN never enters it. No account data, request contents,
user details, job argument values or message text in any event (FR-005 to FR-008).

**Scale/Scope**: One owner, one server. Sentry free tier limits are far above the expected volume.

## Constitution Check

*GATE: Must pass before Phase 0 research. Re-checked after Phase 1 design: still passes.*

| Principle | Result |
|---|---|
| I. A private tool in a public repository | Pass. The DSN is a secret kept out of the repo; specs and fixtures use invented data; the scrubber keeps account data out of an outside service. |
| II. Robotalia calculates, Claude explains | Not affected. No figure is computed and Claude receives nothing new. |
| III. One way to call Claude | Not affected. No Claude call is added. The jobs that call Claude only change their retry setting. |
| IV. Tested without an API key | Pass. Every part has a spec and runs with no network, no DSN and no key. RuboCop and Brakeman stay green. |
| V. Small, focused, polished | Pass. One initializer, one service object with a single `call`, three one-line job changes. |

No violations, so the Complexity Tracking table is empty.

## Project Structure

### Documentation (this feature)

```text
specs/trello_26_sentry-monitoring/
├── plan.md              # This file
├── research.md          # Phase 0: decisions and what was checked
├── data-model.md        # Phase 1: the shape of an error report
├── quickstart.md        # Phase 1: how to prove it works, locally and in production
├── contracts/
│   └── error-report.md  # Phase 1: what a report may and may not contain
└── tasks.md             # Phase 2 (/speckit-tasks, not created here)
```

### Source Code (repository root)

```text
Gemfile                                      # add the three Sentry gems
config/initializers/sentry.rb                # production-only setup, wires in the scrubber
app/services/monitoring/event_scrubber.rb    # new: Monitoring::EventScrubber#call(event, hint)
app/jobs/chat_answer_job.rb                  # no Sidekiq retries
app/jobs/performance_analysis_job.rb         # no Sidekiq retries
app/jobs/import_account_report_job.rb        # two Sidekiq retries
config/deploy.yml                            # SENTRY_DSN as a Kamal secret
.env.deploy.example                          # SENTRY_DSN placeholder, empty
docs/PLAN.md                                 # mark Integrations item 3 as done
spec/services/monitoring/event_scrubber_spec.rb
spec/config/sentry_spec.rb                   # setup: environments, DSN, defaults, failing transport
spec/jobs/*_job_spec.rb                      # retry setting of each job
spec/requests/error_reporting_spec.rb        # a failing page: reported once, nothing private in it
```

**Structure Decision**: This is the existing single Rails app. The scrubber lives in
`app/services/monitoring/`, next to `app/services/ai/`, because it is a small service object with
one public `call`. The initializer holds only configuration and hands the work to the scrubber.

## Complexity Tracking

None.
