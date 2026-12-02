# Robotalia

Robotalia – AI operations for trading robots.

Robotalia is an AI-powered performance dashboard for trading accounts run by trading robots.
The owner imports the trade history of a MetaTrader 5 account (exported report). Robotalia
computes performance metrics (equity curve, drawdown, win rate, profit factor, breakdowns by symbol
and robot), shows them in a fast Hotwire dashboard, and uses Claude to analyse performance and answer
questions about the account in plain language.

First milestone: a deployed demo within 4 days. Prefer a smaller, polished scope over unfinished features.

It is a private tool: only users the owner creates can sign in, and nobody else is invited to use it. Code
quality and tests matter as much as features. The README is a short note for developers, not for users.
The full roadmap is in `docs/PLAN.md`. Read it before starting a new phase.

## Stack
- Ruby 3.4.13, Rails 8.1 (full-stack, Hotwire: Turbo + Stimulus, Tailwind)
- PostgreSQL 16
- Redis + Sidekiq for background jobs (sidekiq-cron for scheduled jobs). Do NOT use Solid Queue.
- Official Anthropic Ruby SDK: `gem "anthropic"` (https://platform.claude.com/docs/en/api/sdks/ruby)
- Admin: Avo (free tier only; custom pages are plain Rails)
- RSpec, FactoryBot, WebMock/VCR for tests
- Docker + docker compose for local dev; Kamal 2 for deployment
- GitHub Actions for CI (RSpec + RuboCop + Brakeman)

## Claude API conventions
- All Claude calls go through service objects in `app/services/ai/` (e.g. `Ai::PerformanceAnalyst`).
  Controllers and models never call the SDK directly.
- One shared client: `Ai::Client.instance` (Anthropic::Client is thread-safe; create it once).
- Models: `claude-sonnet-5-5` for reasoning/analysis, `claude-haiku-5-5` for cheap extraction.
  Keep model names in `config/ai.yml`, never hard-coded in services.
- Use structured outputs / tool use for anything saved to the database. Never parse free text.
- Every Claude call is logged to an `AiCall` record: feature, model, input/output tokens,
  cost, latency, status. The usage page shows cost per feature.
- Use prompt caching for long, repeated system prompts.
- Slow or bulk Claude work runs in Sidekiq jobs, never in the request cycle.
- Claude explains and recommends; it never invents numbers. Every metric shown comes from
  Robotalia's own calculations, and Claude receives those numbers as input.
- API key comes from `ANTHROPIC_API_KEY` (Rails credentials in production). Never commit secrets.

## Later: backtesting optimizer
A settings optimizer for Pine Script strategies may be added later (see docs/PLAN.md). It must never
connect to TradingView (TradingView forbids automation and external optimization); TradingView data
only enters through files the owner exports manually. Not part of the first milestone.

## Coding standards
- Small, focused service objects with a single public `call` method.
- Every service and job has RSpec coverage. Claude calls are stubbed in tests (WebMock/VCR);
  tests must run without an API key.
- RuboCop (rubocop-rails-omakase) must pass.
- Commit in small steps with clear messages.

## Workflow
- Once the repo is on GitHub, every change goes through a pull request: branch from `main`, push
  and open the PR. Name the branch `trello_<card number>_<short-name>`: the card number is the
  digits that start the name part of the card's link (39 in `…/c/<id>/39-…`) and the short name
  is a few lowercase words joined by hyphens, as in `trello_39_remove-merge-prompt`. When the CI
  checks are green, tell the owner it is ready for review, give its link, and stop. Never merge a
  pull request until the owner says that one can be merged; approving a plan or an earlier pull
  request does not count. Never push to `main`.
- Run `/pre-push-check` before every push and pull request.
- Trello: the board is named "Robotalia" (find it by name with the Trello MCP tools; its link stays
  out of this repo). Before starting a step, run `/create-ticket`: it finds the step's card or
  creates it if there is none, and moves it to In progress. Every card has a Description and
  Acceptance criteria. When a step's pull request is opened, move its card to the Review list.
  When the pull request is merged, move the card to Done. A commit alone does not move a card.
  Never copy real account figures into a card.

## Spec-driven development (Spec Kit)
For a new feature, or a change big enough to need design, write the spec, plan and tasks before the
code. Small fixes and wording changes skip it. Spec Kit (`specify` 1.4.5) lives in `.specify/` and
`.claude/skills/speckit-*`. Its commands are started only by the owner: Claude never starts a spec on
its own.
- Run `/create-ticket` first. Then, in this order: `/speckit-specify`, `/speckit-clarify` if
  anything is vague, `/speckit-plan`, `/speckit-tasks`, `/speckit-analyze`, then `/speckit-implement`.
- Start the specify step with `SPECIFY_FEATURE_DIRECTORY=specs/trello_<card number>_<short-name>`
  before the description, so the spec folder matches the card and the branch. Spec Kit creates no
  Git branches (its git extension is not installed): the branch is still named as above.
- Specs, plans and tasks are committed in the pull request that implements them, hold only invented
  data, and are read by `privacy-guard` like any other file.
- `.specify/memory/constitution.md` lists the principles a plan must meet. `CLAUDE.md` wins where
  they differ. Amend the constitution with `/speckit-constitution`, in a pull request.
- The Trello card keeps its short description and acceptance criteria and names the spec folder. The
  spec holds the detail.
- Do not edit the files Spec Kit manages (`.specify/scripts`, `.specify/templates`,
  `.claude/skills/speckit-*`): an upgrade replaces them. Upgrade with `specify self upgrade` and
  `specify integration upgrade claude`, in a pull request of their own, and review the diff.

## Claude Code setup
Shared configuration lives in `.claude/` (`settings.local.json` is personal and ignored).
- Hooks: RuboCop reports on every Ruby file Claude edits. Before a commit,
  `script/check_staged_privacy` blocks private files and secrets. `script/install_git_hooks` runs
  the same check on commits made outside Claude. If it blocks a commit, remove the private data;
  never bypass the check.
- Subagents (read-only): `rails-reviewer` reviews a diff against these rules, `privacy-guard`
  audits a diff or the whole history.
- Subagent (writes code): `frontend-builder` implements a Trello card's frontend work. It never
  commits or changes cards.
- Frontend: `.claude/frontend-guidelines.md` holds the rules for views, helpers, Tailwind, Hotwire
  and their specs. Read it before frontend work. When a conversation or a `frontend-builder` report
  settles on a practice worth keeping, propose the exact line and add it only after the owner
  approves. Change an existing rule rather than adding a near-duplicate.
- Review: `.claude/review-checklist.md` is the one checklist for `rails-reviewer` and for the CI
  review of each pull request. Change review rules there. CI reads it from `main`.
- Skills: `/create-ticket <work>`, `/pre-push-check` and `/add-metric <name> <definition>`.

## Domain language
- Account: one trading account (broker, server, currency, initial balance). The demo account is synthetic.
- AccountImport: one uploaded MT5 report, with stats (new, updated, skipped, errors).
- Deal / Trade: one executed deal or closed position from MT5 (ticket, symbol, side, volume, times,
  prices, SL/TP, commission, swap, profit, comment/magic number). Imports are idempotent by ticket.
- BalanceOperation: deposit, withdrawal or other non-trading balance change.
- Robot: the trading robot a trade belongs to, identified by comment or magic number.
- Metrics: computed by tested Ruby services, never by Claude. Claude receives metrics as input.
- AccountSync (later): adapter interface for live, read-only account access.

## Privacy
This repo is public. Never commit: real account reports or trades, investor passwords or any broker
credentials, real strategy logic or Pine Script, TradingView data exports, PineConnector licenses. Uploaded files and imported bars
stay in the local database/storage. Test fixtures and seeds use synthetic data only.
