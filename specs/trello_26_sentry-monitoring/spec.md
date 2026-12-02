# Feature Specification: Production error monitoring

**Feature Branch**: `trello_26_sentry-monitoring`

**Created**: 2026-12-02

**Status**: Draft

**Input**: User description: "Report errors from the web app and background jobs in production, so I find failures before I notice them. No account or trade data may leave the app."

## Clarifications

### Session 2026-12-02

- Q: What should an error report say about the error's message text, given that messages sometimes contain real values such as a trade figure or a database value? → A: Never send the message text. Send only the error type, where it happened, and the job name.
- Q: When a background job fails and is retried automatically, should the owner be told about the first failed attempt, or only once the job has used up all its retries and still failed? → A: Only when the job has used all its retries and still fails.

## User Scenarios & Testing *(mandatory)*

### User Story 1 - Learn about a failed page request (Priority: P1)

The owner uses the deployed app. A page fails with an unexpected error and the person sees the
standard error page. Without this feature, the owner only finds out if they happen to see it or
check the logs. With it, the failure is reported to a monitoring service, with where it happened,
so the owner hears about it and can look into it.

**Why this priority**: Page errors are what the owner sees first. This is the smallest slice that
already delivers the value: "I find failures before I notice them".

**Independent Test**: In production, trigger a deliberate error on a page. The failure appears in
the monitoring service with its location in the code, and the owner is told about it.

**Acceptance Scenarios**:

1. **Given** the app runs in production, **When** a page request fails with an unexpected error,
   **Then** one report of that failure reaches the monitoring service, with the error type and
   where in the code it happened, and no message text.
2. **Given** the app runs in production, **When** the same page fails again, **Then** the owner
   sees these as repeats of one problem, not as unrelated reports.
3. **Given** a page request ends in a normal "not found" or an access refusal (for example, a
   signed-out visitor), **When** it is handled, **Then** nothing is reported.

---

### User Story 2 - Learn about a failed background job (Priority: P1)

Imports, analyses and chat answers run in background jobs, where a failure is invisible: nobody is
looking at a page. When a job fails, the failure is reported in the same way, with the job's name,
so the owner finds out even though no page showed an error.

**Why this priority**: A failed analysis or chat answer shows only as something that never
arrives. This is where failures are most easily missed, so it is as important as page errors.

**Independent Test**: In production, run a job that raises an error. The failure appears in the
monitoring service with the job's name.

**Acceptance Scenarios**:

1. **Given** the app runs in production, **When** a background job fails with an error and has no
   retries left, **Then** a report reaches the monitoring service naming the job, the error type
   and where it happened.
2. **Given** a job fails and is retried automatically, **When** an attempt fails but retries
   remain, **Then** nothing is reported.
3. **Given** a job whose retries are all used up, **When** its last attempt fails, **Then** exactly
   one report is sent for that job run.

---

### User Story 3 - No private data leaves the app (Priority: P1)

Reports describe failures, never the accounts. Whatever the error was, the report holds no account
figures, trades, robot names, imported report contents, form or request contents, cookies, or the
details of the signed-in user. A person who can read the monitoring service learns that something
failed, and nothing about the owner's trading.

**Why this priority**: The tool handles trading data and the repository is public. A monitoring
service is an outside service, so a leak here is worse than a missed error. This is a condition for
shipping, not a nice-to-have.

**Independent Test**: Trigger a failure while a request carries invented account data (a form value,
a cookie, a signed-in user). Inspect the report that is sent: none of those values appear in it.

**Acceptance Scenarios**:

1. **Given** a page request that carries form values and a session cookie, **When** it fails,
   **Then** the report contains neither the values nor the cookie.
2. **Given** a signed-in owner, **When** a request fails, **Then** the report does not identify
   the user.
3. **Given** a job whose arguments refer to an account, **When** it fails, **Then** the report
   names the job but carries no argument values.
4. **Given** an error whose message contains a trading figure or a database value, **When** it is
   reported, **Then** the report carries no message text, so that content does not leave the app.

---

### User Story 4 - Development and tests stay quiet (Priority: P2)

Reports are only for the deployed app. Errors in a developer's machine or in the test suite do not
reach the monitoring service, so the list stays a list of real failures, and the tests need no
account or network access.

**Why this priority**: It protects the quality of the signal and keeps the suite runnable without
any key, but the feature works without it for the first deploy.

**Independent Test**: Run the app locally and the test suite with an error raised. Nothing is sent.

**Acceptance Scenarios**:

1. **Given** the app runs in development or in the test suite, **When** an error is raised,
   **Then** nothing is sent to the monitoring service.
2. **Given** production has no monitoring address configured, **When** an error is raised,
   **Then** the app behaves as it does today and does not fail because of monitoring.

---

### Edge Cases

- The monitoring service is unreachable or refuses a report: the page or job behaves exactly as if
  monitoring were off, and the failure is not made worse or slower.
- An error occurs while the app starts, before any request: it is reported if the app can still
  send reports, and nothing breaks if it cannot.
- A burst of the same failure (for example, an outage of a service the app depends on) arrives:
  the owner sees one problem with many occurrences, not hundreds of separate alerts.
- Failures the app already expects and handles, such as a refused sign-in, an invalid uploaded
  report or Claude's daily limit being reached, are not errors and are not reported.
- A failure inside a background job whose arguments hold private values (such as an account) must
  not copy those values into the report.

## Requirements *(mandatory)*

### Functional Requirements

- **FR-001**: In production, the system MUST report an unexpected error from a page request to the
  monitoring service, with the error type and where in the code it happened.
- **FR-002**: In production, the system MUST report an error from a background job only when the
  job has used all its retries and still fails, naming the job, the error type and where it
  happened. A failed attempt that will be retried MUST NOT be reported.
- **FR-003**: The system MUST group repeats of the same failure as one problem, so the owner is
  not flooded.
- **FR-004**: The system MUST NOT report outcomes it handles on purpose: not found, access refused,
  failed sign-in, an invalid uploaded report, and Claude's daily limit being reached.
- **FR-005**: The system MUST NOT send request contents (form values, query parameters, bodies),
  cookies or headers to the monitoring service.
- **FR-006**: The system MUST NOT send the identity or any detail of the signed-in user.
- **FR-007**: The system MUST NOT send background job argument values.
- **FR-008**: The system MUST NOT send the error's message text. A report carries only the error
  type, where it happened and, for a job, the job's name.
- **FR-009**: The system MUST send nothing from development or test, and MUST NOT need a network or
  an account to run the test suite.
- **FR-010**: The monitoring address MUST be supplied by the deployment, never kept in the
  repository, and the app MUST run normally when it is not set.
- **FR-011**: A failure of the monitoring service itself MUST NOT break, delay or change what a
  page request or a job does.
- **FR-012**: The owner MUST be notified of a new problem without opening the app.
- **FR-013**: The system MUST tag every reported error with the environment name.

### Key Entities *(include if feature involves data)*

- **Error report**: one occurrence of a failure, sent to the monitoring service. Holds the error
  type, where it happened, whether it came from a page or a job, and the job name when it is a
  job. Holds no message text, account data, request contents or user details.
- **Problem**: repeats of the same failure grouped by the monitoring service. The owner reads
  problems, not single reports.

## Success Criteria *(mandatory)*

### Measurable Outcomes

- **SC-001**: A deliberate failure in a page request in production reaches the monitoring service
  and the owner is notified within 5 minutes, without the owner doing anything.
- **SC-002**: A deliberate failure in a background job in production reaches the monitoring
  service and the owner is notified within 5 minutes of the job's last attempt failing.
- **SC-003**: In a check with invented account data in the request, the session and the job
  arguments, 0 of those values appear in any report that is sent.
- **SC-004**: When the monitoring service is unreachable, 100% of page requests and jobs give the
  same response or result as when it is working, and none fails because of it.
- **SC-005**: The test suite and local development send 0 reports and need no monitoring account.
- **SC-006**: Repeats of the same failure show as one problem with its occurrences, not as
  separate problems.

## Assumptions

- The monitoring service is a hosted one on its free tier, as the Trello card says. Which service
  and how it is wired in are decided in the plan, not here.
- "Notified" means the monitoring service's own message to the owner (for example an email), set up
  in the service. Building a notification system in the app is out of scope.
- The owner is the only reader of the reports. No other people or teams are added.
- Only unexpected errors are reported. Handled outcomes (see FR-004) are normal behaviour.
- A failed attempt that will be retried is not an error to the owner: only the final failure is
  reported. The owner accepts that a job that keeps failing is reported only after its last retry,
  which can be some time after the first failure. How many retries a job has is decided in the plan.
- The app is reported to as one environment, production. Separate staging reports are out of scope.
- Reading errors from Claude Code (the monitoring service's MCP server) is a separate card and out
  of scope here.
- Performance monitoring and tracing are out of scope: only errors are reported.
- Notification timing (FR-012, SC-001, SC-002) and grouping (FR-003, SC-006) are checked by hand once
  after the deploy, not by an automated spec, because they depend on the monitoring service.
- Data privacy follows the project constitution: the repository and the specs hold only invented
  data.
