# Robotalia: build plan

Tagline: "Robotalia – AI operations for trading robots"

Milestone: a deployed, demo-ready version within 4 days.
Goal: a polished Rails 8.1 app that showcases modern Rails and applied AI, built with Claude Code.
First product: an AI-powered performance dashboard for a trading account.

Done: setup (Rails 8.1, PostgreSQL 16 + Redis via docker compose, Sidekiq, RSpec/WebMock/VCR,
RuboCop/Brakeman, CI workflow, Dockerfiles), Day 1 (sign-in, models, MT5 .xlsx import,
synthetic demo account), Day 2 (deploy, metrics, dashboard) and Day 3 (Claude call logging and the
daily cap, the performance analyst and its evals, the "Ask Robotalia" chat). The Day 4 redeploy is done.

Each step ends with green tests and a commit. Prefer a smaller, polished, working scope over
unfinished features. If a day's work runs late, cut scope, not quality.

## Production
- Production holds only the synthetic demo account. Real reports and trades stay on the owner's machine.
- Report imports are disabled in production.
- Claude calls are capped per day, to limit what paid requests can cost.
- Unexpected errors from the web app and from Sidekiq jobs are reported to Sentry when `SENTRY_DSN` is
  set. Reports hold the error type and where it happened, never its message, the request, the user or
  a job's arguments.
- Only users the owner creates can sign in. The app is not offered to the public, and the README does
  not invite anyone to use it.

## Data source
- Day 1-4: import trade history from a MetaTrader 5 account report (exported by the owner from
  the MT5 terminal, History tab -> Report). Support the formats MT5 actually produces (check the
  real file: HTML and/or XLSX). Imports are idempotent (dedupe by deal/position ticket).
- A synthetic demo account (seeds) so the deployed demo never shows real data.

## Day 1: Foundation and import
1. Finish single-owner authentication from the stash; Sidekiq web UI behind sign-in. Users get a
   `demo` flag.
2. Models: Account (broker, server, currency, initial balance), Deal and Trade (ticket,
   symbol, side, volume, open/close time and price, SL/TP, commission, swap, profit, comment/magic
   number), BalanceOperation (deposits/withdrawals), Robot, AccountImport. A Deal is the raw row from
   the report; a Trade is the closed position derived from its deals.
3. MT5 report import: Active Storage upload + Sidekiq job, parsing, validation, idempotent upsert,
   import status and summary (new, updated, skipped, errors) shown live with Turbo Streams.
4. Idempotent seeds: a realistic synthetic demo account (several symbols and robots, ~6 months).

Notes from Day 1:
- Only the .xlsx report is supported. Add HTML only if needed.
- Trades come from the report's Positions section: deals name their order, not their position.
  The entry deal's comment names the robot. The report has no magic number.
- Merging a position that is listed once per partial close is covered by a synthetic test only;
  no real report with a partial close has been checked.
- Times are broker server time, stored as written.

## Day 2: Deploy, then the performance dashboard
Done:
1. Server setup (`script/server/setup.sh`: updates, SSH keys only, Docker, firewall, swap) and a
   bare Kamal 2 deploy (web, Sidekiq, PostgreSQL, Redis, SSL). https://robotalia.app is live with
   the synthetic demo account, so each later step only needs `bin/kamal deploy`. Server address,
   hostname and database password come from `.env.deploy` (see `.env.deploy.example`). Report
   imports are switched off in production (`IMPORTS_ENABLED`).
2. Group robots by model: drop the Long/Short token (any case, any position) from the comment and
   group by what is left, so `M3_EURUSD_Long` and `M3_EURUSD_Short` are one robot,
   "Model 3 · EURUSD". The long/short breakdown comes from the trade side. The demo keeps real,
   common symbols (EURUSD, GBPUSD, XAUUSD, US30, NAS100) with invented trades and robot names.
3. `Metrics` service objects (pure Ruby, fully tested): net profit, return %, win rate, profit
   factor, expectancy, average win/loss, max drawdown (amount and %), longest losing streak,
   equity and balance curves, monthly returns. A win is net profit > 0 (profit + commission +
   swap); break-even trades are counted separately. MT5 counts them as winners, so the dashboard
   also shows the MT5-style win rate and explains the difference.
4. Dashboard page: KPI cards, equity curve with drawdown, monthly returns heatmap,
   breakdown by symbol and by robot, trades table with server-side sorting, filters and
   pagination (Turbo Frames).
5. Date-range, symbol and robot filters that update the whole page without a full reload.
6. Fast queries, measured with `bin/rails perf:dashboard` (a throwaway account of 10.6K trades):
   the unfiltered dashboard takes about 220 ms on the development laptop and a filtered one about
   35 ms. About half of the unfiltered time is Ruby building the equity curve. No new indexes or
   cached snapshots are needed. Redeploy.

Notes from Day 2:
- Returns, for the whole range and for each month: net profit / (balance when the period starts +
  deposits during it). With a symbol or robot filter the capital is still the whole account's.
- Drawdown is measured from the balance peak, which deposits and withdrawals move by their own
  amount. Max drawdown in money and in percent are each the largest, so they can be different dips.
- Charts show one point per day (the day's close and its deepest drawdown).

## Before Day 3: tooling and GitHub
So that all later work goes through pull requests:
1. Claude Code setup in `.claude/`: the `/pre-push-check` and `/add-metric` skills, the read-only
   `rails-reviewer` and `privacy-guard` subagents, and hooks (RuboCop after edits, a privacy check
   before commits).
2. Privacy audit of the whole repo and its history, with `privacy-guard` and gitleaks, before
   anything is public.
3. Public GitHub repo, `main` protected with required CI checks, and Claude GitHub Actions for PR
   review and `@claude` mentions.
4. Trello through MCP: cards move to Review when their PR opens and to Done when it is merged.

## Day 3: Claude features
1. AiCall model and logging, the daily Claude-call cap, and the `/ai_usage` page (tokens, cost,
   latency, errors per feature).
2. `Ai::PerformanceAnalyst`: receives computed metrics (never raw guesses) and returns structured
   output: summary, strengths, risks, unusual patterns, suggestions. Runs in a Sidekiq job; the
   finished result is broadcast to the page. Clearly labelled as analysis, not financial advice.
3. "Ask Robotalia" chat: Claude with three read-only tools over the account (`metrics_for`,
   `trades_between`, `breakdown_by_symbol`). Each answer is broadcast when complete. Token
   streaming only if time is left.
4. Evals in `spec/evals/`: the analyst on 2-3 fixed metric sets, recorded with VCR, asserting the
   structure and that every number it quotes was in its input.

## Day 4: Ship
1. Redeploy to the VPS.
2. A short developer README: what it is (a private tool), the architecture diagram, how Claude is
   used and kept in check, how to run it locally, how to run the tests. No screenshots, no live link
   and no sign-in details.
3. Final check: fresh `docker compose up --build`, seeds, sign in, import a sample report, dashboard,
   AI summary, chat. The local check uses the synthetic sample report.
4. Optional, if time is left: Avo resources (free tier).

## Integrations
Items 1, 4 and Trello are part of "Before Day 3". Item 3 is built. The rest are not started and not
yet assigned to a day. The privacy rules in CLAUDE.md apply to all of them: tokens and other secrets stay out of
the repo, and no real account data goes to an outside service.

1. GitHub PR workflow and Claude GitHub Actions: changes go through pull requests with CI, and
   Claude works on them through GitHub Actions.
2. MCP servers for development: Trello, GitHub and Sentry.
3. Sentry monitoring: error monitoring for the web app and Sidekiq jobs. Built, with its spec in
   `specs/trello_26_sentry-monitoring/`. It reports in production only, a scrubber removes everything
   about an account from each report, and a job is reported after its last retry. It starts working
   once the owner creates the Sentry project, sets `SENTRY_DSN` in `.env.deploy` and deploys; the
   quickstart in the spec folder is the check to run then.
4. Claude Code hooks for this project.
5. A UI designed in Figma and implemented through the Figma MCP server.
6. Stretch: a Robotalia MCP server.

## Later
- Live, read-only account sync behind an `AccountSync` adapter interface (MT5 report import is the
  first adapter). A sidekiq-cron job upserts by ticket. Credentials and sessions use Active Record
  Encryption, never code or logs. Verify the real API responses before writing a parser.
- Settings optimizer for Pine Script strategies on exported TradingView data, with a broker
  emulator matching TradingView's Strategy Tester and walk-forward validation.
- Drawdown watchdog with alerts; weekly AI report email.

## Architecture (target)
MT5 report (manual export) -> Upload -> Rails 8.1 -> Sidekiq import job -> PostgreSQL
Dashboard (Hotwire, Turbo Streams/Frames) <- Metrics services <- PostgreSQL
Ai::PerformanceAnalyst / chat tools (Claude, via Sidekiq) -> broadcast results; AiCall logging
Deploy: Kamal 2 -> VPS (web, sidekiq, postgres, redis)
