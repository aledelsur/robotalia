require "rails_helper"

# Without the `:sentry` tag the setup is exactly as the app boots it: no DSN, and the test environment.
RSpec.describe "Sentry setup outside production" do
  it "boots with no DSN, as the whole suite does, and sends nothing" do
    expect(Sentry.initialized?).to be(true)
    expect(Sentry.configuration.dsn).to be_nil
    expect(Sentry.configuration.sending_allowed?).to be(false)
    expect(Sentry.capture_exception(RuntimeError.new("unexpected"))).to be_nil
  end

  it "is switched on for production only" do
    expect(Sentry.configuration.enabled_environments).to eq([ "production" ])
  end

  it "sends nothing from any other environment, even when a DSN is set" do
    configuration = Sentry.configuration.dup
    configuration.dsn = Sentry::TestHelper::DUMMY_DSN

    expect(configuration.environment).to eq("test")
    expect(configuration.sending_allowed?).to be(false)
  end
end

# What happens when the monitoring service cannot be reached: the page or the job carries on as it would
# without monitoring, and the app's own error is the one that comes out. Here the transport raises in the
# same thread, the hardest case; in production the SDK sends from a background worker, which isolates it
# further.
RSpec.describe "Sentry setup when the monitoring service is down", type: :request do
  include Sentry::TestHelper

  let(:attempts) { [] }
  let(:down) do
    attempts = self.attempts
    Class.new(Sentry::DummyTransport) do
      define_method(:send_event) { |*| attempts << :event && raise("monitoring is down") }
      define_method(:send_envelope) { |*| attempts << :envelope && raise("monitoring is down") }
    end
  end

  before do
    transport = down
    setup_sentry_test { |config| config.transport.transport_class = transport }
  end

  after { teardown_sentry_test }

  it "lets a failing page fail as it would without monitoring" do
    sign_in
    allow_any_instance_of(Metrics::Dashboard).to receive(:call).and_raise(NoMethodError, "something broke")

    expect { get account_path(create(:account)) }.to raise_error(NoMethodError, "something broke")
    expect(attempts).not_to be_empty # the report really was attempted, and failed
  end

  it "lets a failing job fail as it would without monitoring" do
    exchange = create(:chat_exchange)
    allow_any_instance_of(Ai::ChatAssistant).to receive(:call).and_raise("secret detail")

    expect { ChatAnswerJob.perform_now(exchange) }.to raise_error(RuntimeError, "secret detail")
    expect(exchange.reload).to be_failed
    expect(attempts).not_to be_empty
  end

  it "does not touch a page that works" do
    sign_in

    get root_path

    expect(response).to have_http_status(:ok)
  end
end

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

    # The same path Sidekiq takes in production: the SDK's server middleware wraps the job and adds what
    # it knows about it to the scope, and then the error handler reports the failure.
    it "sends none of the job's arguments" do
      job = sidekiq_payload_for(ChatAnswerJob, create(:chat_exchange))
              .merge("queue" => "default", "args" => [ { "arguments" => [ "Falcon-7", 4812.50, "10.20.30.40" ] } ])

      begin
        Sentry::Sidekiq::SentryContextServerMiddleware.new.call(nil, job, "default") { raise error }
      rescue RuntimeError
        Sentry::Sidekiq::ErrorHandler.new.call(error, { context: "Job raised exception", job: }, Sidekiq.default_configuration)
      end

      event = sentry_events.sole
      expect(event.to_json_compatible.to_json).not_to include("Falcon-7", "4812.5", "10.20.30.40", "unexpected")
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
