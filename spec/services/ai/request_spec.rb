require "rails_helper"

RSpec.describe Ai::Request do
  let(:url) { "https://api.anthropic.com/v1/messages" }
  let(:body) do
    {
      id: "msg_test", type: "message", role: "assistant", model: "claude-haiku-5-5",
      content: [ { type: "text", text: "Hi" } ], stop_reason: "end_turn", stop_sequence: nil,
      usage: { input_tokens: 1_000, output_tokens: 500, cache_creation_input_tokens: nil, cache_read_input_tokens: 200 }
    }
  end

  # A client that does not retry, so a stubbed failure is answered at once.
  before do
    allow(Ai::Client).to receive(:instance).and_return(Anthropic::Client.new(api_key: "test-key", max_retries: 0))
  end

  def request
    described_class.new(feature: "smoke", model_role: :extraction, max_tokens: 20,
                        messages: [ { role: "user", content: "Say hi" } ]).call
  end

  def stub_api(status: 200, response: body)
    stub_request(:post, url).to_return(status:, body: response.to_json, headers: { "content-type" => "application/json" })
  end

  it "returns the message and logs tokens, cost and latency" do
    stub_api

    expect(request.content.first.text).to eq("Hi")
    expect(AiCall.sole).to have_attributes(
      feature: "smoke", model: "claude-haiku-5-5", status: "ok", input_tokens: 1_000, output_tokens: 500,
      cache_creation_input_tokens: 0, cache_read_input_tokens: 200, cost_usd: BigDecimal("0.000352"),
      latency_ms: be >= 0, error_class: nil
    )
  end

  it "sends the model configured for the role" do
    stub = stub_api.with(body: hash_including("model" => "claude-haiku-5-5", "max_tokens" => 20))
    request

    expect(stub).to have_been_requested
  end

  { 429 => Anthropic::Errors::RateLimitError, 500 => Anthropic::Errors::InternalServerError }.each do |status, error|
    it "logs a #{status} answer and raises it again" do
      stub_api(status:, response: { type: "error", error: { type: "api_error", message: "no" } })

      expect { request }.to raise_error(error)
      expect(AiCall.sole).to have_attributes(status: "error", error_class: error.name, cost_usd: 0)
    end
  end

  it "logs a connection timeout and raises it again" do
    stub_request(:post, url).to_timeout

    expect { request }.to raise_error(Anthropic::Errors::APIConnectionError)
    expect(AiCall.sole.status).to eq("error")
  end

  it "sends nothing once the daily cap is reached" do
    allow(Ai).to receive(:config).and_return(Ai.config.merge(daily_call_cap: 0))

    expect { request }.to raise_error(Ai::CapReached)
    expect(a_request(:post, url)).not_to have_been_made
    expect(AiCall.sole).to have_attributes(status: "capped", latency_ms: nil)
  end
end
