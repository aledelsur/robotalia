# Data Model: Production error monitoring

The feature adds no table, column or stored record. Nothing about an error is kept in Robotalia's
database. The two entities in the spec describe what is sent to the monitoring service.

## Error report (an event, sent once, never stored here)

| Field | Content | Source |
|---|---|---|
| Error type | The exception's class name, such as `NoMethodError` | The exception |
| Location | The stack trace: file paths, line numbers and method names from the app's own code | The exception |
| Origin | `web` for a page request or `job` for a background job | Tag worked out by the scrubber from the transaction name |
| Job name | The job's class name, for a job only | Tag worked out by the scrubber from the transaction name |
| Environment | `production` | The event's own environment field (SDK default) |

A report has **no** message text, request section, user section, job arguments, breadcrumbs, extra
data, local variable values or cookies. The full list is in [contracts/error-report.md](contracts/error-report.md).

## Problem (held by the monitoring service)

Repeats of the same failure, grouped by the service from the error type and location. The owner
reads problems. Robotalia does not model them.

## Rules from the requirements

- The report is built from an allow-list: anything not listed above is removed, so a field added by
  a later SDK version is removed too (FR-005 to FR-008).
- If scrubbing raises, the report is not sent (fail closed).
- A report is only built in production, and only when `SENTRY_DSN` is set (FR-009, FR-010).
- A job is reported once, after its last retry, or at once when it has no retries (FR-002).
