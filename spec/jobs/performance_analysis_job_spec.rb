require "rails_helper"

RSpec.describe PerformanceAnalysisJob do
  let(:analysis) { create(:performance_analysis) }
  let(:answer) { build(:performance_analysis, :completed).slice(:result, :model).symbolize_keys }

  def broadcasts = ActionCable.server.pubsub.broadcasts(analysis.to_gid_param)

  def stub_analyst(&)
    allow_any_instance_of(Ai::PerformanceAnalyst).to receive(:call, &)
  end

  it "runs on Sidekiq's default queue" do
    expect(described_class.new.queue_name).to eq("default")
  end

  # Sidekiq would otherwise retry a job that raises, up to 25 times. This one never repeats a paid
  # call, so a failure is final and is reported to Sentry at once.
  it "is not retried by Sidekiq" do
    expect(sidekiq_payload_for(described_class, analysis)).to include("retry" => false)
  end

  it "saves the answer and shows each step" do
    received = nil
    stub_analyst { received = analysis.input and answer }

    described_class.perform_now(analysis)

    expect(analysis.reload).to be_completed
    expect(analysis).to have_attributes(result: answer[:result], model: "claude-sonnet-5-5", error_message: nil)
    expect(received).to eq(analysis.input)
    expect(broadcasts.size).to eq(2)
    expect(broadcasts.first).to include("Analyzing")
    expect(broadcasts.last).to include("The account made a small profit", "Not financial advice")
  end

  it "sends the saved figures to the analyst" do
    expect(Ai::PerformanceAnalyst).to receive(:new).with(analysis.input).and_return(instance_double(Ai::PerformanceAnalyst, call: answer))

    described_class.perform_now(analysis)
  end

  {
    "the daily limit is reached" => [ Ai::CapReached.new, Ai::CapReached.new.message ],
    "the answer is not valid" => [ Ai::PerformanceAnalyst::InvalidAnalysis.new("Claude declined to analyze this view."), "Claude declined to analyze this view." ],
    "the API is down" => [ Anthropic::Errors::APIConnectionError.new(url: URI("https://api.anthropic.com"), message: "boom"), PerformanceAnalysisJob::UNREACHABLE ],
    "there is no API key" => [ Ai::Client::MissingApiKey.new("secret instructions"), PerformanceAnalysisJob::UNREACHABLE ]
  }.each do |situation, (error, message)|
    it "fails with a plain message and no retry when #{situation}" do
      stub_analyst { raise error }

      expect { described_class.perform_now(analysis) }.not_to raise_error

      expect(analysis.reload).to be_failed.and have_attributes(error_message: message, result: nil)
      expect(broadcasts.last).to include(message, "Try again")
    end
  end

  it "fails and re-raises on an unexpected error, without showing its details" do
    stub_analyst { raise "secret detail" }

    expect { described_class.perform_now(analysis) }.to raise_error(RuntimeError, "secret detail")

    expect(analysis.reload).to be_failed.and have_attributes(error_message: described_class::UNEXPECTED)
    expect(broadcasts.last).not_to include("secret detail")
  end

  %i[processing completed failed].each do |status|
    it "does nothing when the analysis is already #{status}" do
      analysis.update!(status:)
      expect(Ai::PerformanceAnalyst).not_to receive(:new)

      described_class.perform_now(analysis)

      expect(broadcasts).to be_empty
    end
  end

  it "logs the Claude call when it runs against the API" do
    allow(Ai::Client).to receive(:instance).and_return(Anthropic::Client.new(api_key: "test-key", max_retries: 0))
    reply = { id: "m", type: "message", role: "assistant", model: "claude-sonnet-5-5", stop_reason: "end_turn", stop_sequence: nil,
              content: [ { type: "text", text: answer[:result].to_json } ], usage: { input_tokens: 500, output_tokens: 200 } }
    stub_request(:post, "https://api.anthropic.com/v1/messages").to_return(status: 200, body: reply.to_json, headers: { "content-type" => "application/json" })

    described_class.perform_now(analysis)

    expect(analysis.reload).to be_completed
    expect(AiCall.sole).to have_attributes(feature: "performance_analysis", status: "ok")
  end
end
