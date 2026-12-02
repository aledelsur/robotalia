# Reports unexpected errors from the web app and from Sidekiq jobs to Sentry, so a failure is found
# without waiting to notice it. See specs/trello_26_sentry-monitoring/ for the reasons.
#
# - Production only, and only when SENTRY_DSN is set. With no DSN, as in development and in the test
#   suite, nothing is built or sent. The DSN is a deploy secret and never goes in this repository.
# - Nothing about an account leaves the app. Every kind of data the SDK can collect is switched off
#   here, and Monitoring::EventScrubber then clears whatever is left, so a setting that changes in a
#   later version of the SDK cannot start sending data by itself.
# - A job is reported once, after its last retry. Jobs that handle their own failures and only raise
#   for the error log say how many retries they get (see sidekiq_options in app/jobs).
Sentry.init do |config|
  config.dsn = ENV["SENTRY_DSN"].presence
  config.enabled_environments = %w[ production ]

  # What the SDK collects.
  config.breadcrumbs_logger = []
  data = config.data_collection
  data.user_info = false
  data.cookies = false
  data.http_headers.request = false
  data.http_headers.response = false
  data.http_bodies = []
  data.url_query_params = false
  data.graphql.document = false
  data.graphql.variables = false
  data.database_query_data = false
  data.queues = false
  data.stack_frame_variables = false

  # What is sent, last of all.
  config.before_send = ->(event, hint) { Monitoring::EventScrubber.new.call(event, hint) }

  # Outcomes the app handles on purpose. The jobs already rescue these, so they never get here today;
  # listing them keeps a later change from starting to report them. A missing record and a refused
  # request are already excluded by the SDK.
  config.excluded_exceptions += %w[ Ai::CapReached Mt5Report::Parser::InvalidReport ]

  # Tell the owner once a job has used all its retries, not at each failed attempt.
  config.sidekiq.report_after_job_retries = true
end
