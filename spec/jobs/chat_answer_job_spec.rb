require "rails_helper"

RSpec.describe ChatAnswerJob do
  let(:exchange) { create(:chat_exchange) }
  let(:result) { Ai::ChatAssistant::Result.new(answer: "Net profit was 75.0 USD.", tool_calls: [ { "name" => "metrics_for", "input" => {} } ], model: "claude-sonnet-5-5") }

  def broadcasts = ActionCable.server.pubsub.broadcasts(Turbo::StreamsChannel.send(:stream_name_from, [ exchange.session, exchange.account ]))

  def stub_assistant(&)
    allow_any_instance_of(Ai::ChatAssistant).to receive(:call, &)
  end

  it "runs on Sidekiq's default queue" do
    expect(described_class.new.queue_name).to eq("default")
  end

  # Sidekiq would otherwise retry a job that raises, up to 25 times. This one never repeats a paid
  # call, so a failure is final and is reported to Sentry at once.
  it "is not retried by Sidekiq" do
    expect(sidekiq_payload_for(described_class, exchange)).to include("retry" => false)
  end

  it "saves the answer and shows each step to this conversation" do
    stub_assistant { result }

    described_class.perform_now(exchange)

    expect(exchange.reload).to be_completed
    expect(exchange).to have_attributes(answer: "Net profit was 75.0 USD.", model: "claude-sonnet-5-5", error_message: nil,
                                        tool_calls: [ { "name" => "metrics_for", "input" => {} } ])
    expect(broadcasts.size).to eq(3)
    expect(broadcasts.first).to include("Looking at the figures")
    expect(broadcasts.second).to include("Net profit was 75.0 USD.", "Looked at: Figures (all closed trades)")
  end

  it "brings the form back when the answer is ready, so the next question can be asked" do
    stub_assistant { result }

    described_class.perform_now(exchange)

    expect(broadcasts.first).not_to include("chat_form")
    expect(broadcasts.last).to include("chat_form", "chat_exchange[question]", "Your question", "/accounts/#{exchange.account_id}/chat")
    expect(broadcasts.last).not_to include("You can ask the next question once")
  end

  it "does not tell any other conversation" do
    stub_assistant { result }
    other = create(:chat_exchange)

    described_class.perform_now(exchange)

    other_stream = Turbo::StreamsChannel.send(:stream_name_from, [ other.session, other.account ])
    expect(ActionCable.server.pubsub.broadcasts(other_stream)).to be_empty
  end

  it "asks the assistant about this exchange" do
    expect(Ai::ChatAssistant).to receive(:new).with(exchange).and_return(instance_double(Ai::ChatAssistant, call: result))

    described_class.perform_now(exchange)
  end

  {
    "the daily limit is reached" => [ Ai::CapReached.new, Ai::CapReached.new.message ],
    "Claude declines" => [ Ai::ChatAssistant::Failed.new("Claude declined to answer this question."), "Claude declined to answer this question." ],
    "the API is down" => [ Anthropic::Errors::APIConnectionError.new(url: URI("https://api.anthropic.com"), message: "boom"), ChatAnswerJob::UNREACHABLE ],
    "there is no API key" => [ Ai::Client::MissingApiKey.new("secret instructions"), ChatAnswerJob::UNREACHABLE ]
  }.each do |situation, (error, message)|
    it "fails with a plain message and no retry when #{situation}" do
      stub_assistant { raise error }

      expect { described_class.perform_now(exchange) }.not_to raise_error

      expect(exchange.reload).to be_failed.and have_attributes(error_message: message, answer: nil)
      expect(broadcasts.second).to include(message)
      expect(broadcasts.last).to include("chat_form", "Your question")
    end
  end

  it "fails and re-raises on an unexpected error, without showing its details" do
    stub_assistant { raise "secret detail" }

    expect { described_class.perform_now(exchange) }.to raise_error(RuntimeError, "secret detail")

    expect(exchange.reload).to be_failed.and have_attributes(error_message: described_class::UNEXPECTED)
    expect(broadcasts.join).not_to include("secret detail")
  end

  %i[processing completed failed].each do |status|
    it "does nothing when the exchange is already #{status}" do
      exchange.update!(status:)
      expect(Ai::ChatAssistant).not_to receive(:new)

      described_class.perform_now(exchange)

      expect(broadcasts).to be_empty
    end
  end
end
