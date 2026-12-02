# Robotalia

AI operations for trading robots.

[![CI](https://github.com/aledelsur/robotalia/actions/workflows/ci.yml/badge.svg)](https://github.com/aledelsur/robotalia/actions/workflows/ci.yml)

Robotalia is a **private tool**. Only users the owner creates can sign in, and nobody else is invited
to use it. This README is a short note for developers.

It is a performance dashboard for trading accounts run by trading robots. The owner imports the trade
history of a MetaTrader 5 account (an exported report), Robotalia calculates the performance figures,
and Claude reads those figures and explains them in plain language.

## What it does

- **Imports** an MT5 report (`.xlsx`). Importing the same report again changes nothing, because trades
  are matched by ticket.
- **Calculates** the figures in tested Ruby services: equity curve, drawdown, win rate, profit factor,
  returns by month, and breakdowns by symbol and by robot.
- **Shows** them in a Hotwire dashboard (Turbo Frames and Stimulus, with Tailwind), filtered by date,
  symbol and robot.
- **Analyses** a view of the account with Claude: a summary, strengths, risks, unusual patterns and
  suggestions.
- **Answers questions** in a chat ("Ask Robotalia"): Claude looks at the account through three
  read-only tools.
- **Tracks what Claude costs**: every call is logged, and a usage page shows tokens, cost and latency
  for each feature.

## How it works

```mermaid
flowchart LR
  Report["MT5 report (.xlsx)"] --> Import["Import job (Sidekiq)"]
  Import --> DB[("PostgreSQL")]
  DB --> Metrics["Metrics services"]
  Metrics --> Dashboard["Dashboard (Hotwire)"]
  Metrics --> Tools["Analyst figures and chat tools"]
  Tools --> Request["Ai::Request: daily cap and logging"]
  Request <--> Claude["Claude API"]
  Request --> Log[("AiCall log")]
  Request --> Jobs["Analysis and chat jobs (Sidekiq)"]
  Jobs --> DB
  Jobs -- "Turbo Streams" --> Dashboard
```

Rails 8.1 serves the pages. Slow work (imports and every Claude call) runs in Sidekiq jobs, and the
finished result is pushed to the open page with Turbo Streams. PostgreSQL holds the data, and Redis
carries the jobs and the live updates.

## How Claude is used, and kept in check

- **Claude explains, Robotalia calculates.** Every figure comes from Robotalia's own services. Claude
  receives them as input, and is told to quote them exactly and never calculate, count or compare them
  into new numbers.
- **One way in.** All Claude calls go through `Ai::Request` (`app/services/ai/`), which uses a single
  shared client. Controllers and models never call the API themselves.
- **Little data leaves.** Claude gets calculated totals, and in the chat a few trade fields (closing
  time, symbol, side, volume, net profit and robot name). Never a login, broker, server, ticket,
  comment, price, stop loss or take profit.
- **Cost control.** Each call is saved as an `AiCall` (feature, model, tokens, cost, latency, status),
  a daily limit on calls protects the budget, and a failed job is never retried, so no second paid call
  is made.
- **Structured answers.** The analysis is requested as a JSON schema and checked in code before it is
  saved. A refusal, a cut-off or an invalid answer is saved as a failed analysis with a plain message.
- **Evals.** `spec/evals/` runs the analyst on three invented accounts and checks that every number it
  quotes is in the figures it was given. The answers are recorded once and replayed, so the evals run
  offline.

## Stack

Ruby 3.4, Rails 8.1 (Hotwire, Tailwind), PostgreSQL 16, Redis and Sidekiq, the official Anthropic Ruby
SDK, RSpec with FactoryBot, WebMock and VCR, RuboCop and Brakeman, GitHub Actions, and Docker with
Kamal 2 for deployment.

## Run it locally

You need Docker.

```sh
cp .env.example .env
```

Edit `.env`: set `OWNER_PASSWORD` (at least 12 characters), and `ANTHROPIC_API_KEY` if you want the
Claude features. Without a key the app still works, and the AI actions say Claude could not be reached.

```sh
docker compose up --build
```

The first start installs the gems and prepares the database, so it takes a few minutes. When the web
service is healthy, run this in a second terminal. It creates the owner account and a synthetic demo
account (all of its data is invented):

```sh
docker compose exec web bin/rails db:seed
```

Open http://localhost:3000 and sign in with `OWNER_EMAIL` and `OWNER_PASSWORD` from `.env`. To import a
report, use "Import report". A synthetic sample is in `spec/fixtures/files/mt5_report_sample.xlsx`; it has
one deliberately invalid row, so the import reports one row error.

Change `WEB_PORT`, `POSTGRES_PORT` and `REDIS_PORT` in `.env` if something else uses those ports.

## Run the tests

The tests need no API key. Claude calls are stubbed or replayed from recordings.

```sh
docker compose exec -e RAILS_ENV=test web bundle exec rspec
bin/rubocop
bin/brakeman
```

CI runs the same checks, plus a dependency audit, on every pull request.

To record the analyst's evals again after changing its prompt (this makes three real Claude calls):

```sh
rm spec/cassettes/analyst/*.yml && VCR_RECORD=1 bundle exec rspec spec/evals
```

## Deploy

Kamal 2 deploys the web service, Sidekiq, PostgreSQL and Redis to a single server. Copy
`.env.deploy.example` to `.env.deploy` (ignored by git), fill it in, and run `bin/kamal deploy`.
Production secrets live in the encrypted Rails credentials, which need `config/master.key`. That
key is never committed. Report imports are switched off in production, which holds only the synthetic
demo account.

Production errors from the web app and from Sidekiq jobs are reported to Sentry when `SENTRY_DSN` is set
in `.env.deploy`. A report holds the error type and where it happened, and nothing about an account.

## More documents

- `CLAUDE.md`: the rules the project is built by, including privacy, how Claude is called, and the
  pull request workflow.
- `docs/PLAN.md`: the roadmap and what is done.
- `.claude/`: the shared Claude Code setup (hooks, skills and review agents).
- `specs/` and `.specify/`: feature specs and the Spec Kit setup for spec-driven development.

This repository is public. It holds no real account data, credentials or strategy code.
