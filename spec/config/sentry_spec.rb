require "rails_helper"

# The app's Sentry setup in config/initializers/sentry.rb, seen through the events it would send.
RSpec.describe "Sentry setup", :sentry do
  describe "outcomes the app handles on purpose" do
    [ Ai::CapReached, Mt5Report::Parser::InvalidReport, ActiveRecord::RecordNotFound ].each do |error_class|
      it "does not report #{error_class}" do
        Sentry.capture_exception(error_class.new)

        expect(sentry_events).to be_empty
      end
    end

    it "does report an error nobody expected" do
      Sentry.capture_exception(RuntimeError.new("unexpected"))

      expect(sentry_events.size).to eq(1)
    end
  end

  # What Sidekiq does when a job raises: it hands the job, as the hash it was queued with plus its retry
  # count, to the SDK's error handler. The payloads are the real ones, built from the job classes.
  describe "failed jobs" do
    include SidekiqPayloads

    let(:error) { RuntimeError.new("unexpected") }

    def report_failure(job_class, record, **job_options)
      job = sidekiq_payload_for(job_class, record).merge("queue" => "default", **job_options)
      Sentry::Sidekiq::ErrorHandler.new.call(error, { context: "Job raised exception", job: }, Sidekiq.default_configuration)
    end

    it "reports a job that is not retried at once, with its name and where it came from" do
      report_failure(ChatAnswerJob, create(:chat_exchange))

      event = sentry_events.sole
      expect(event.exception.values.last.type).to eq("RuntimeError")
      expect(event.transaction).to eq("Sidekiq/ChatAnswerJob")
      expect(event.tags).to eq(origin: "job", job: "ChatAnswerJob")
    end

    describe "a job with two retries" do
      let(:import) { create(:account_import) }

      it "does not report the first failed attempt" do
        report_failure(ImportAccountReportJob, import, "retry" => 2)

        expect(sentry_events).to be_empty
      end

      it "does not report the failed first retry" do
        report_failure(ImportAccountReportJob, import, "retry" => 2, "retry_count" => 0)

        expect(sentry_events).to be_empty
      end

      it "reports the failed last retry, once" do
        report_failure(ImportAccountReportJob, import, "retry" => 2, "retry_count" => 1)

        expect(sentry_events.size).to eq(1)
        expect(sentry_events.sole.tags).to eq(origin: "job", job: "ImportAccountReportJob")
      end
    end
  end
end
