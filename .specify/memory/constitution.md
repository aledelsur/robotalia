# Robotalia Constitution

Robotalia is an AI-powered performance dashboard for trading accounts run by trading robots. These
are the principles that every spec, plan and task list must satisfy. `CLAUDE.md` is the authority
for the details and wins where the two differ.

## Core Principles

### I. A private tool in a public repository
Only users the owner creates can sign in, and nobody else is invited to use the app. The repository
is public, so a spec, plan, fixture or test never contains a real account report, trade, broker
detail, credential or strategy logic. Examples and test data are invented.

### II. Robotalia calculates, Claude explains
Every figure comes from Robotalia's own tested Ruby services. Claude receives those figures as input,
quotes them exactly, and never invents, calculates or rounds a number. Only calculated totals and a
few limited trade fields (closing time, symbol, side, volume, net profit, robot name) are ever sent
to Claude, never a login, broker, server, ticket, comment or price.

### III. One way to call Claude
Every Claude call goes through `Ai::Request` in `app/services/ai/`, which uses one shared client.
Model names live in `config/ai.yml`. Every call is logged and counted against a daily limit. Slow or
bulk work runs in a Sidekiq job, never in the request. Anything saved from Claude is structured and
checked in code; free text is never parsed.

### IV. Tested without an API key
Every service and job has RSpec coverage, including failures and empty cases. Claude is stubbed or
replayed from recordings, so the whole suite runs with no key. RuboCop (omakase) and Brakeman must
pass. A feature that shapes Claude's output has evals that check what it writes.

### V. Small, focused, polished
Services are small, with a single public `call` method. Prefer a smaller, polished scope over
unfinished features. If time runs short, cut scope, not quality.

## Workflow

- Every change is a pull request from a branch named `trello_<card number>_<short-name>`, with a
  Trello card that has a Description and Acceptance criteria.
- `/pre-push-check` runs before every push, and `privacy-guard` reads what is about to go public.
- The owner reviews and approves each pull request before it is merged. Claude never merges on its
  own.
- A spec lives in `specs/` and is committed with the change that implements it.

## Governance

This constitution lists principles, and `CLAUDE.md` holds the working rules. A plan that conflicts
with a principle here must change the plan or amend the principle, in a pull request the owner
approves. Complexity must be justified. Use `CLAUDE.md` for runtime guidance.

**Version**: 1.0.0 | **Ratified**: 2026-12-02 | **Last Amended**: 2026-12-02
