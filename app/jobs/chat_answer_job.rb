# Asks Claude to answer a chat question and shows each step on the page. A failure is saved with
# a message for the user, and is never retried, so that no second paid call is made.
class ChatAnswerJob < ApplicationJob
  queue_as :default
  # An error that is raised again after the failure is saved must not be retried: Sidekiq would run the
  # job again, which returns at once, and Sentry would wait for a last retry that hides the error.
  sidekiq_options retry: false

  UNREACHABLE = "Claude could not be reached. Try again in a few minutes."
  UNEXPECTED = "Something went wrong while answering. Try again."

  def perform(exchange)
    # Sidekiq runs a job again after a crash. One that already started must not call Claude twice.
    return unless exchange.queued?

    change_status(exchange, status: :processing)
    result = Ai::ChatAssistant.new(exchange).call
    change_status(exchange, status: :completed, answer: result.answer, tool_calls: result.tool_calls, model: result.model)
  rescue Ai::CapReached, Ai::ChatAssistant::Failed => e
    fail_exchange(exchange, e.message)
  rescue Anthropic::Errors::APIError, Ai::Client::MissingApiKey
    fail_exchange(exchange, UNREACHABLE)
  rescue StandardError
    # The details go to the job's error log, not to the page.
    fail_exchange(exchange, UNEXPECTED)
    raise
  end

  private
    def fail_exchange(exchange, message)
      change_status(exchange.reload, status: :failed, error_message: message)
    end

    # The conversation's page listens to its session and account, so no one else gets the update.
    def change_status(exchange, **attributes)
      exchange.update!(attributes)
      stream = [ exchange.session, exchange.account ]

      Turbo::StreamsChannel.broadcast_replace_to(
        stream, target: ActionView::RecordIdentifier.dom_id(exchange), partial: "chat_exchanges/exchange", locals: { exchange: }
      )
      # Once the answer is in, the form comes back so the next question can be asked.
      return unless exchange.finished?

      Turbo::StreamsChannel.broadcast_replace_to(
        stream, target: "chat_form", partial: "chat_exchanges/form", locals: { account: exchange.account, in_flight: false }
      )
    end
end
