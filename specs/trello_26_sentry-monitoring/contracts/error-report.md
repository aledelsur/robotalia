# Contract: what an error report may contain

The only external interface this feature adds is the report Robotalia sends to the monitoring
service. This file is the contract the scrubber and its specs are written against. The specs use
invented values only.

## Allowed

| Part of the event | Allowed content |
|---|---|
| Exception type | The class name |
| Stack trace | Frames of the app's code: file, line, method name |
| Tags | `origin` (`web` or `job`) and `job` (the job's class name), worked out by the scrubber from the transaction name. Every other tag is removed |
| Transaction name | `Controller#action` for a page, `Sidekiq/<JobClass>` for a job |
| Event identity | The ID, timestamp, environment, SDK name and version, platform |

## Not allowed (the scrubber removes it, or the event is dropped)

| Part of the event | Why |
|---|---|
| Exception message text and any top-level message | May hold a figure, a robot name or a database value (FR-008, clarification) |
| Request section: URL query, form values, body, cookies, headers | Account and session data (FR-005) |
| User section: id, email, IP address, username | Identifies the owner (FR-006) |
| Job arguments | May refer to an account (FR-007) |
| Breadcrumbs | Log and query lines can hold values |
| Extra data, other contexts, local variable values, source lines beyond the frame | Unbounded and untested content |

## Behaviour

- **Fail closed**: if scrubbing raises, the event is dropped and nothing is sent.
- **Idempotent**: scrubbing an already scrubbed event changes nothing.
- **Off by default**: outside production, or without `SENTRY_DSN`, no event is built or sent.
- **Handled outcomes**: `Ai::CapReached` and `Mt5Report::Parser::InvalidReport`, and the SDK's usual
  not-found and routing errors, are never reported (FR-004).
- **Service failure**: if the monitoring service is unreachable, the request or job is unaffected
  (FR-011).

## How the specs use it

`spec/services/monitoring/event_scrubber_spec.rb` builds events that carry invented private values in
every "not allowed" part and checks that none survives. `spec/requests/error_reporting_spec.rb`
checks the same on an event produced by a real failing request.
