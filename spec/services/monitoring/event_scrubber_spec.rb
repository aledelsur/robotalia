require "rails_helper"

RSpec.describe Monitoring::EventScrubber do
  # Every value below is invented. Each one stands for something that must never leave the app.
  let(:private_values) do
    [
      "Falcon-7",                 # a robot name
      "4,812.50", "4812.50",      # an account figure, as written in a message and in a form
      "owner@example.test",       # the signed-in user's email
      "session-cookie-value-123", # a cookie
      "10.20.30.40",              # an IP address
      "SELECT balance FROM accounts WHERE name = 'Falcon-7'" # a query, as a breadcrumb would hold it
    ]
  end

  # An event as the SDK builds it with every kind of data collection switched on, so the scrubber is
  # tested against the most the SDK could send and not against the app's own settings.
  def build_event(transaction: "AccountsController#show")
    config = Sentry::Configuration.new
    config.dsn = Sentry::TestHelper::DUMMY_DSN # without a valid one the SDK builds no event at all
    config.data_collection = Sentry::DataCollection.new
    config.data_collection.stack_frame_variables = true
    event = Sentry::Client.new(config).event_from_exception(failure)

    event.message = "Net profit was 4,812.50 for Falcon-7"
    event.transaction = transaction
    event.user = { id: 42, email: "owner@example.test", username: "owner", ip_address: "10.20.30.40" }
    event.tags = { request_id: "abc", queue: "default", jid: "a1b2c3", robot: "Falcon-7" }
    event.extra = { robot: "Falcon-7", balance: "4812.50" }
    event.contexts = {
      sidekiq: { "class" => "ChatAnswerJob", "args" => [ { "arguments" => [ "Falcon-7", 4812.50 ] } ] },
      trace: { trace_id: "0123456789abcdef", span_id: "fedcba98" }
    }
    event.rack_env = Rack::MockRequest.env_for(
      "/accounts/9/trades?robot=Falcon-7", method: "POST", input: "balance=4812.50",
      "CONTENT_TYPE" => "application/x-www-form-urlencoded",
      "HTTP_COOKIE" => "last_account=session-cookie-value-123", "REMOTE_ADDR" => "10.20.30.40"
    )
    event.breadcrumbs = Sentry::BreadcrumbBuffer.new(10).tap do |buffer|
      buffer.record(Sentry::Breadcrumb.new(category: "db.sql", message: "SELECT balance FROM accounts WHERE name = 'Falcon-7'"))
    end
    event
  end

  def failure
    raise "Net profit was 4,812.50 for Falcon-7"
  rescue => error
    error
  end

  def serialized(event) = event.to_json_compatible.to_json

  it "removes every private value from the event" do
    event = build_event

    # The event really does carry them before it is scrubbed.
    expect(serialized(event)).to include(*private_values.first(5))

    result = described_class.new.call(event)

    expect(serialized(result)).not_to include(*private_values)
  end

  it "sends no message text" do
    result = described_class.new.call(build_event)

    expect(result.message).to be_blank
    expect(result.exception.values.map(&:value)).to all(be_blank)
  end

  it "keeps the error type and where the error happened" do
    result = described_class.new.call(build_event)
    exception = result.exception.values.last
    frame = exception.stacktrace.frames.last

    expect(exception.type).to eq("RuntimeError")
    expect(frame.filename).to end_with("event_scrubber_spec.rb")
    expect(frame.lineno).to be_a(Integer)
    expect(frame.function).to include("failure")
  end

  it "removes source lines and local variables from the stack frames" do
    frames = described_class.new.call(build_event).exception.values.flat_map { |value| value.stacktrace.frames }

    expect(frames).to all(have_attributes(vars: nil, pre_context: nil, context_line: nil, post_context: nil))
  end

  it "removes the request, the user, the breadcrumbs and the extra data" do
    result = described_class.new.call(build_event)

    expect(result.request.to_h.values.compact).to be_empty
    expect(result.user).to be_empty
    expect(result.breadcrumbs).to be_nil
    expect(result.extra).to be_empty
    expect(result.contexts).to be_empty
  end

  it "keeps the environment and the identity of the event" do
    event = build_event
    result = described_class.new.call(event)

    expect(result.environment).to eq(event.environment)
    expect(result.event_id).to eq(event.event_id)
  end

  describe "tags" do
    it "keeps only where the failure came from, for a page" do
      result = described_class.new.call(build_event(transaction: "AccountsController#show"))

      expect(result.tags).to eq(origin: "web")
    end

    it "keeps only where the failure came from and the job's class, for a job" do
      result = described_class.new.call(build_event(transaction: "Sidekiq/ChatAnswerJob"))

      expect(result.tags).to eq(origin: "job", job: "ChatAnswerJob")
    end

    it "has no tags when it cannot tell where the failure came from" do
      result = described_class.new.call(build_event(transaction: nil))

      expect(result.tags).to be_empty
    end
  end

  it "changes nothing when it is applied again" do
    once = described_class.new.call(build_event)
    twice = described_class.new.call(once)

    expect(twice.to_json_compatible).to eq(once.to_json_compatible)
  end

  it "keeps an event whose threads section has no frames, as the SDK builds it" do
    expect(build_event.threads).to be_present
    expect(described_class.new.call(build_event)).to be_a(Sentry::ErrorEvent)
  end

  it "drops an event whose threads section has frames, which it cannot clean" do
    event = build_event
    event.add_threads_interface(backtrace: caller)

    expect(described_class.new.call(event)).to be_nil
  end

  it "drops the event, and does not raise, when scrubbing fails" do
    event = build_event
    allow(event).to receive(:contexts=).and_raise(RuntimeError, "Falcon-7 4812.50")

    expect(described_class.new.call(event)).to be_nil
  end

  it "does not log the failure's message when scrubbing fails" do
    event = build_event
    allow(event).to receive(:contexts=).and_raise(RuntimeError, "Falcon-7 4812.50")
    allow(Rails.logger).to receive(:error)

    described_class.new.call(event)

    expect(Rails.logger).to have_received(:error).with(satisfy { |message| message.include?("RuntimeError") && !message.include?("Falcon-7") })
  end
end
