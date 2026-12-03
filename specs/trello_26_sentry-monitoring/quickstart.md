# Quickstart: prove production error monitoring works

Details of the report are in [contracts/error-report.md](contracts/error-report.md). All values below
are invented.

## 1. Automated checks (no network, no DSN, no key)

```sh
docker compose run --rm web bundle exec rspec spec/services/monitoring spec/config/sentry_spec.rb spec/requests/error_reporting_spec.rb spec/jobs
bin/rubocop && bin/brakeman --quiet --no-pager
```

Expected:

- The scrubber removes message text, request, user, job arguments, breadcrumbs and extra data, and
  drops the event when scrubbing fails (FR-005 to FR-008).
- The setup reports nothing in test or development, and runs with no DSN (FR-009, FR-010).
- A failing request produces one event with the error type, the location, the environment tag and
  nothing private (FR-001, FR-013, SC-003).
- A transport that raises changes nothing for a request or a job (FR-011, SC-004).
- Each job's retry setting is as planned: the two Claude jobs have none, the import has two
  (FR-002).

## 2. Look at the setup locally

In a console with `RAILS_ENV=production` and no DSN, `Sentry.initialized?` is false and a raised error
behaves as before (US4, scenario 2).

## 3. Check it in production, once, after the deploy

Prerequisites: a Sentry project on the free tier, its DSN saved as `SENTRY_DSN` in `.env.deploy`,
a notification set for new problems, and the deploy key loaded in the shell's SSH agent.

1. Deploy with `bin/kamal deploy`.
2. Page failure: run a one-off error in the web container, for example
   `bin/kamal app exec --reuse --roles=web 'bin/rails runner "Sentry.capture_exception(RuntimeError.new(%q(invented value 123))); Sentry.close"'`,
   or add and remove a temporary route that raises. Without `--roles=web` the command runs in the
   job container too and sends two events; without `Sentry.close` the runner can exit before the
   event is sent. Expected: a new problem in Sentry within 5 minutes, and the email from Sentry
   arrives (SC-001, FR-012).
3. Job failure: enqueue a temporary job that raises. Expected: one problem naming the job, after its
   last retry, within 5 minutes of that (SC-002).
4. Grouping: trigger the same deliberate failure three times. Expected: one problem in Sentry with
   three occurrences, and one email, not three (FR-003, SC-006).
5. Privacy: open the event in Sentry. Expected: the message text is empty, and there is no request,
   user, arguments or breadcrumbs section (SC-003). The text `invented value 123` appears nowhere.
   For the job's event, also check that no job arguments appear under any context or extra section.
6. Remove the temporary route or job.

## 4. Done when

All of section 1 passes in CI, and section 3 has been done once and the owner has seen the email.
