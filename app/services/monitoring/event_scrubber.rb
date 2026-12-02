module Monitoring
  # Cleans an error event just before it is sent to the monitoring service, so that nothing about an
  # account leaves the app. What a report may hold is listed in
  # specs/trello_26_sentry-monitoring/contracts/error-report.md: the error type, where it happened
  # (the stack frames), the environment, and two tags that say whether it came from a page or a job.
  #
  # It works from that list. Everything else is cleared, including whatever a later version of the SDK
  # adds, and an event it cannot clean is dropped (returns nil) instead of being sent as it is.
  class EventScrubber
    JOB_TRANSACTION = %r{\ASidekiq/(?<job>.+)\z}
    PAGE_TRANSACTION = /\A.+#.+\z/

    # Sentry calls this as `before_send`, so it takes the event and the SDK's hint.
    def call(event, _hint = nil)
      raise "a thread carries stack frames" if thread_frames?(event)

      tags = tags_for(event.transaction)
      clear_text(event)
      clear_request(event.request)
      clear_exceptions(event.try(:exception))
      event.tags = tags
      event
    rescue StandardError => error
      # Only the class goes to the log: the message may hold the very value this was meant to remove.
      Rails.logger.error("Monitoring::EventScrubber dropped an error event: #{error.class}")
      nil
    end

    private
      def clear_text(event)
        event.message = ""
        event.user = {}
        event.extra = {}
        event.contexts = {}
        event.breadcrumbs = nil
        event.attachments = []
      end

      def clear_request(request)
        return unless request

        %i[ url method data query_string cookies headers env ].each { |part| request.public_send("#{part}=", nil) }
      end

      def clear_exceptions(exception)
        Array(exception&.values).each do |value|
          value.value = ""
          Array(value.stacktrace&.frames).each { |frame| clear_frame(frame) }
        end
      end

      # Keeps the file, the line and the method name, and drops the source around the line and the
      # values of the local variables.
      def clear_frame(frame)
        frame.vars = nil
        frame.pre_context = nil
        frame.context_line = nil
        frame.post_context = nil
      end

      # Every error event has a threads section, which holds only a thread id and name. The SDK adds
      # frames to it only when asked to attach a stack trace, which this app never does, and they
      # cannot be cleaned from outside, so an event that has them is not sent.
      def thread_frames?(event)
        Array(event.try(:threads)&.to_h&.fetch(:values, nil)).any? { |thread| thread[:stacktrace] }
      end

      def tags_for(transaction)
        case transaction.to_s
        when JOB_TRANSACTION then { origin: "job", job: Regexp.last_match[:job] }
        when PAGE_TRANSACTION then { origin: "web" }
        else {}
        end
      end
  end
end
