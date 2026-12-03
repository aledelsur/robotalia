---

description: "Task list for production error monitoring"
---

# Tasks: Production error monitoring

**Input**: Design documents from `/specs/trello_26_sentry-monitoring/`

**Prerequisites**: [plan.md](plan.md), [spec.md](spec.md), [research.md](research.md), [data-model.md](data-model.md), [contracts/error-report.md](contracts/error-report.md), [quickstart.md](quickstart.md)

**Tests**: Included. The constitution (principle IV) requires a spec for every service and job, and the
privacy promise is only worth something if a spec proves it. Write each spec first and watch it fail.

**Organization**: Tasks are grouped by user story. The scrubber is in the Foundational phase because
no event may be sent before it exists, even for a story that only needs the page error report.

## Format: `[ID] [P?] [Story] Description`

- **[P]**: Can run in parallel (different files, no dependency on an unfinished task)
- **[Story]**: The user story the task belongs to
- All commands run through `docker compose run --rm web ...`, as in the README
- Every value in a spec is invented. Never put a real figure, robot name or DSN in the repository.

## Phase 1: Setup

**Purpose**: Dependencies and the secret the deploy needs

- [X] T001 Add `sentry-ruby`, `sentry-rails` and `sentry-sidekiq` to `Gemfile`, run `bundle install` in the web container, and commit the changed `Gemfile.lock`. Use the newest 6.x releases that support Rails 8.1 and Sidekiq 8.1 (check each gem's changelog), and note the versions in the commit message
- [X] T002 [P] Add `SENTRY_DSN` to the `env.secret` list in `config/deploy.yml`, add the line `SENTRY_DSN=$SENTRY_DSN` to `.kamal/secrets` (next to `ROBOTALIA_DATABASE_PASSWORD`, which is read the same way), add an empty `SENTRY_DSN=` line with a short comment to `.env.deploy.example`, and change the first comment in `bin/kamal` so it also mentions the Sentry DSN. Leave the DSN itself out of the repository

---

## Phase 2: Foundational (blocks every user story)

**Purpose**: The scrubber and the setup that all events pass through

**⚠️ CRITICAL**: No user story work can begin until this phase is complete

- [X] T003 Add `spec/support/sentry.rb`: a helper, built on the SDK's own `Sentry::TestHelper`, that takes the app's real Sentry setup from `config/initializers/sentry.rb`, adds a fake DSN, the test environment and the SDK's in-memory dummy transport, exposes the events that were "sent", and restores everything after each example. The specs must exercise the real initializer settings, not a copy of them
- [X] T004 [P] Write `spec/services/monitoring/event_scrubber_spec.rb` against [contracts/error-report.md](contracts/error-report.md) and watch it fail. Build events carrying an invented value in every "not allowed" part (exception message, top-level message, request form values and cookies, user id and email, Sidekiq job arguments, breadcrumbs, extra data, other contexts) and check none survives, while the exception type, the stack frames, the environment and the tags `origin` and `job` (worked out from the transaction name) do, and every other tag is removed. Also check: scrubbing an already scrubbed event changes nothing, and an event that makes scrubbing raise is dropped (`call` returns `nil`)
- [X] T005 Implement `Monitoring::EventScrubber` in `app/services/monitoring/event_scrubber.rb`: one public `call(event, hint = nil)` that returns the cleaned event or `nil`, built from an allow-list so a part the SDK adds later is removed too. Make T004 pass
- [X] T006 Create `config/initializers/sentry.rb`: `enabled_environments = ["production"]`, the DSN from `SENTRY_DSN` (do nothing when it is empty), `send_default_pii = false`, `breadcrumbs_logger = []`, `before_send` calling `Monitoring::EventScrubber`, `excluded_exceptions` extended with `Ai::CapReached` and `Mt5Report::Parser::InvalidReport`, and `config.sidekiq.report_after_job_retries = true`. Keep configuration only; no logic. Run `bin/rubocop` on both new files

**Checkpoint**: Events can be built, scrubbed and read in specs. Nothing is sent outside production.

---

## Phase 3: User Story 1 - Learn about a failed page request (Priority: P1) 🎯 MVP

**Goal**: An unexpected error in a page request in production is reported once, with its type and location.

**Independent Test**: In a request spec, a failing page produces one event with the error type, the
location and the environment tag, and a "not found" or a refused request produces none.

### Tests for User Story 1

- [X] T007 [US1] Write `spec/requests/error_reporting_spec.rb` with the helper from T003: a page whose controller action raises (stub an existing action) produces exactly one event carrying the error type, a stack trace in the app's own code and the environment tag `production` (FR-001, FR-013); the same failure twice produces two events with the same error type and top frame, which is what the service groups on (US1, scenario 2); a request to a missing record or by a signed-out visitor produces no event (US1, scenario 3). The raised error may reach the spec through the stack, so expect and rescue it
- [X] T008 [US1] Write `spec/config/sentry_spec.rb` with a first group on `excluded_exceptions`: `Ai::CapReached` and `Mt5Report::Parser::InvalidReport` are never reported, and a not-found error is not reported (FR-004)

### Implementation for User Story 1

- [X] T009 [US1] Run T007 and T008. Fix `config/initializers/sentry.rb` for anything they show, until both pass. If T006 already satisfies them, say so in the commit message instead of making a change

**Checkpoint**: A failing page is reported once, privately, and expected outcomes are not. This alone is a shippable MVP.

---

## Phase 4: User Story 2 - Learn about a failed background job (Priority: P1)

**Goal**: A job that has used all its retries and still fails is reported once, with its name.

**Independent Test**: A job with retries turned off is reported at once; a job with retries left is
not reported on a failed attempt; each job has the retry setting from the plan.

### Tests for User Story 2

- [X] T010 [P] [US2] Extend `spec/jobs/chat_answer_job_spec.rb` and `spec/jobs/performance_analysis_job_spec.rb` (retry is off) and `spec/jobs/import_account_report_job_spec.rb` (retry is 2): enqueue each job with Sidekiq's fake testing mode (`require "sidekiq/testing"`, queue adapter `:sidekiq` for the example) and check the queued payload's `"retry"` value. This also settles the open point in [research.md](research.md) section 6: that `sidekiq_options` takes effect on these Active Job classes under Sidekiq 8.1.7
- [X] T011 [US2] Add to `spec/config/sentry_spec.rb` a group on failed jobs. Read the SDK's `Sentry::Sidekiq::ErrorHandler` to see which job hash it expects, then call it directly with a failing job: with `"retry" => false` exactly one event is reported, tagged with the job's class name and the origin `job`; with `"retry" => 2` and attempts left it reports none; with the last retry it reports one (FR-002, US2 scenarios 1 to 3). Before writing it, read what the SDK's Sidekiq integration attaches to an event and which part does it (the error handler or the server middleware), and write the spec against the part that really builds the event

### Implementation for User Story 2

- [X] T012 [P] [US2] In `app/jobs/chat_answer_job.rb` add `sidekiq_options retry: false`, so a failure is reported at once and no paid call is repeated. Fix the class comment if it no longer matches
- [X] T013 [P] [US2] In `app/jobs/performance_analysis_job.rb` add `sidekiq_options retry: false`, for the same reason as T012
- [X] T014 [P] [US2] In `app/jobs/import_account_report_job.rb` add `sidekiq_options retry: 2` (the import is idempotent by ticket, so a retry is safe)
- [X] T015 [US2] Run T010 and T011. If `sidekiq_options` has no effect on these Active Job classes, fall back to `Sidekiq.default_job_options` in `config/initializers/sidekiq.rb` and note the change in [research.md](research.md) section 6. Keep the retry setting visible in each job's spec

**Checkpoint**: A failed job is reported once, after its last retry, and a transient failure that recovers is not.

---

## Phase 5: User Story 3 - No private data leaves the app (Priority: P1)

**Goal**: Show on real events, not only on hand-built ones, that no private value is sent.

**Independent Test**: A request and a job carrying invented private values fail, and none of those
values appears anywhere in the serialized event.

### Tests for User Story 3

- [X] T016 [US3] In `spec/requests/error_reporting_spec.rb` add a signed-in request (use `spec/support/authentication.rb`) that carries an invented form value, query parameter and cookie, and then fails. Serialize the event with `to_hash.to_json` and check that none of those values, the user's email, or the exception's message text appears (SC-003, US3 scenarios 1, 2 and 4)
- [X] T017 [US3] In `spec/config/sentry_spec.rb` add a failing job whose arguments hold an invented robot name and account figure. Run it through the same path Sidekiq uses in production: the SDK's Sidekiq server middleware and error handler together (Sidekiq's testing mode with the middleware added to the server chain), not the handler alone. Check neither value appears in the serialized event while the job's class name does (US3, scenario 3). If the SDK's context can't be reproduced in a spec, say so in the commit message and rely on quickstart §3 step 5 for that one check

### Implementation for User Story 3

- [X] T018 [US3] Run T016 and T017. Fix `app/services/monitoring/event_scrubber.rb` for any part of the event they show that it misses, and add that case to the unit spec from T004 so it cannot return

**Checkpoint**: The privacy promise is proved on real events.

---

## Phase 6: User Story 4 - Development and tests stay quiet (Priority: P2)

**Goal**: Nothing is sent outside production, and monitoring can never harm a request or a job.

**Independent Test**: In the test environment and in production without a DSN nothing is sent and
nothing fails; a failing transport changes nothing.

### Tests for User Story 4

- [X] T019 [US4] In `spec/config/sentry_spec.rb` add a group that checks: with the app's normal test setup no event is built or sent (SC-005); setup with an empty `SENTRY_DSN` raises nothing and leaves reporting off (FR-010); a transport that raises on every send does not change the response of a failing page or the result of a job, apart from the original error (FR-011, SC-004)

### Implementation for User Story 4

- [X] T020 [US4] Run T019. Fix `config/initializers/sentry.rb` for anything it shows, until it passes. If T006 already satisfies it, say so in the commit message

**Checkpoint**: All four stories work independently.

---

## Phase 7: Polish & Cross-Cutting Concerns

- [X] T021 [P] Update `docs/PLAN.md`: mark Integrations item 3 (Sentry monitoring) as done, and add the `SENTRY_DSN` setting to the Production section. Add `SENTRY_DSN` to `README.md` only if the README already lists settings
- [X] T022 Run the whole suite and checks: `bundle exec rspec`, `bin/rubocop` and `bin/brakeman --quiet --no-pager --exit-on-warn --exit-on-error`. All must pass with no DSN and no network
- [ ] T023 Run `/pre-push-check`, which includes the `privacy-guard` read of the commits. The spec files in `specs/trello_26_sentry-monitoring/` are part of the pull request
- [X] T024 Owner step: create the Sentry project on the free tier, save its DSN in `.env.deploy` (git ignores it), set up the notification for a new problem, then deploy and follow section 3 of [quickstart.md](quickstart.md). Do this after the pull request is merged and the owner agrees. Done 2026-12-03 (US region): the page-failure, grouping and privacy checks passed and one email arrived; the job-failure check was skipped because the job specs cover it
- [ ] T025 Open the pull request from `trello_26_sentry-monitoring` with the Trello card's acceptance criteria, move card 26 to Review, and stop. Do not merge until the owner says so

---

## Dependencies & Execution Order

### Phase Dependencies

- **Setup (Phase 1)**: starts at once. T001 and T002 touch different files.
- **Foundational (Phase 2)**: needs T001. T003 and T004 can start together, T005 needs T004, T006 needs T003 and T005. It blocks every story.
- **User Stories (Phases 3 to 6)**: all need Phase 2. Stories 1, 2 and 4 are independent of each other. Story 3 adds checks to files that Stories 1 and 2 create, so do it after them.
- **Polish (Phase 7)**: needs the stories you want to ship. T024 and T025 come last, in that order only after the owner agrees.

### Within Each User Story

- Write the spec, watch it fail, then make it pass.
- `spec/config/sentry_spec.rb` is edited by T008, T011, T017 and T019 in turn, so those tasks are never run in parallel.
- `spec/requests/error_reporting_spec.rb` is edited by T007, then T016.

### Parallel Opportunities

- T001 and T002 (Setup); T003 and T004 (Foundational).
- T012, T013 and T014 (three different job files).
- T010 can be written while T008 is being done, since they are different files.

### Parallel Example: User Story 2

```text
Task: "T012 sidekiq_options retry: false in app/jobs/chat_answer_job.rb"
Task: "T013 sidekiq_options retry: false in app/jobs/performance_analysis_job.rb"
Task: "T014 sidekiq_options retry: 2 in app/jobs/import_account_report_job.rb"
```

---

## Implementation Strategy

### MVP First (User Story 1 only)

1. Phase 1 (Setup) and Phase 2 (Foundational, including the scrubber).
2. Phase 3 (User Story 1).
3. **Stop and check**: a failing page is reported once, with nothing private in it.

The scrubber is part of the MVP on purpose. A version that reports before it is scrubbed would break
the privacy requirement, so there is no earlier slice to ship.

### Incremental Delivery

1. Setup, Foundational and Story 1: failing pages are reported.
2. Add Story 2: failed jobs are reported, after their last retry.
3. Add Story 3: the privacy promise is proved on real events.
4. Add Story 4: nothing outside production, and monitoring that cannot hurt a request.
5. This is one pull request: the whole feature is small, and the owner reviews it once.

---

## Notes

- Commit after each task or small group, with a clear message.
- Use only invented data in specs, as the constitution requires (principle I).
- T024 is the first step that touches a real outside service: it needs the owner's Sentry account and the deploy key, and Claude does not start it on its own.
