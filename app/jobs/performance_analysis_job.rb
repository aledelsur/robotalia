# Asks Claude for the analysis and shows each step on the page. A failure is saved with a
# message for the user, and is never retried, so that no second paid call is made.
class PerformanceAnalysisJob < ApplicationJob
  queue_as :default
  # An error that is raised again after the failure is saved must not be retried: Sidekiq would run the
  # job again, which returns at once, and Sentry would wait for a last retry that hides the error.
  sidekiq_options retry: false

  UNREACHABLE = "Claude could not be reached. Try again in a few minutes."
  UNEXPECTED = "The analysis stopped on an unexpected error."

  def perform(analysis)
    # Sidekiq runs a job again after a crash. One that already started must not call Claude twice.
    return unless analysis.queued?

    change_status(analysis, status: :processing)
    answer = Ai::PerformanceAnalyst.new(analysis.input).call
    change_status(analysis, status: :completed, **answer)
  rescue Ai::CapReached, Ai::PerformanceAnalyst::InvalidAnalysis => e
    fail_analysis(analysis, e.message)
  rescue Anthropic::Errors::APIError, Ai::Client::MissingApiKey
    fail_analysis(analysis, UNREACHABLE)
  rescue StandardError
    # The details go to the job's error log, not to the page.
    fail_analysis(analysis, UNEXPECTED)
    raise
  end

  private
    def fail_analysis(analysis, message)
      change_status(analysis.reload, status: :failed, error_message: message)
    end

    def change_status(analysis, **attributes)
      analysis.update!(attributes)
      Turbo::StreamsChannel.broadcast_replace_to(
        analysis,
        target: ActionView::RecordIdentifier.dom_id(analysis),
        partial: "accounts/analysis/panel",
        locals: { account: analysis.account, analysis:, filter_params: analysis.filter_params }
      )
    end
end
