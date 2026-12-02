require "rails_helper"

RSpec.describe Ai::PerformanceAnalyst do
  let(:url) { "https://api.anthropic.com/v1/messages" }
  let(:payload) { { "currency" => "USD", "summary" => { "trades" => 3, "net_profit" => "75.0" } } }
  let(:answer) do
    {
      "summary" => "The account made 75.0 USD over 3 trades.",
      "strengths" => [ "Net profit is positive." ],
      "risks" => [ "Only 3 trades." ],
      "unusual_patterns" => [ "Nothing unusual." ],
      "suggestions" => [ "Review the largest trade." ]
    }
  end

  before do
    allow(Ai::Client).to receive(:instance).and_return(Anthropic::Client.new(api_key: "test-key", max_retries: 0))
  end

  def reply(text: answer.to_json, stop_reason: "end_turn")
    {
      id: "msg_test", type: "message", role: "assistant", model: "claude-sonnet-5-5", stop_reason:, stop_sequence: nil,
      content: text ? [ { type: "text", text: } ] : [],
      usage: { input_tokens: 900, output_tokens: 300, cache_creation_input_tokens: nil, cache_read_input_tokens: nil }
    }
  end

  def stub_reply(**options)
    stub_request(:post, url).to_return(status: 200, body: reply(**options).to_json, headers: { "content-type" => "application/json" })
  end

  def analyze = described_class.new(payload).call

  it "returns the checked answer and the model that wrote it" do
    stub_reply

    expect(analyze).to eq(result: answer, model: "claude-sonnet-5-5")
  end

  it "logs the call under its own feature" do
    stub_reply
    analyze

    expect(AiCall.sole).to have_attributes(feature: "performance_analysis", model: "claude-sonnet-5-5", status: "ok", input_tokens: 900, output_tokens: 300)
  end

  it "sends the figures, the instructions and the answer's shape" do
    stub = stub_reply
    analyze

    expect(stub.with { |request|
      body = JSON.parse(request.body)
      body["model"] == "claude-sonnet-5-5" &&
        body["messages"] == [ { "role" => "user", "content" => JSON.generate(payload) } ] &&
        body["system"].include?("Use only numbers that appear in the JSON") &&
        body["system"].include?("Do not count or compare things into new numbers") &&
        body["system"].include?("never in field names") &&
        body.dig("output_config", "format", "type") == "json_schema" &&
        body.dig("output_config", "format", "schema", "required") == %w[summary strengths risks unusual_patterns suggestions] &&
        body.dig("output_config", "format", "schema", "additionalProperties") == false
    }).to have_been_requested
  end

  # Each one builds a wrong answer from the right one.
  {
    "text that is not JSON" => ->(_) { "Here is my analysis." },
    "a list instead of an object" => ->(_) { "[]" },
    "a missing field" => ->(right) { right.except("risks").to_json },
    "an extra field" => ->(right) { right.merge("advice" => "buy").to_json },
    "an empty summary" => ->(right) { right.merge("summary" => " ").to_json },
    "an empty list" => ->(right) { right.merge("risks" => []).to_json },
    "too many items" => ->(right) { right.merge("risks" => %w[a b c d e f]).to_json },
    "an item that is not text" => ->(right) { right.merge("strengths" => [ 5 ]).to_json },
    "a summary that is too long" => ->(right) { right.merge("summary" => "a" * 1_201).to_json }
  }.each do |name, wrong|
    it "refuses #{name}" do
      stub_reply(text: wrong.call(answer))

      expect { analyze }.to raise_error(described_class::InvalidAnalysis)
    end
  end

  it "refuses a reply with no text" do
    stub_reply(text: nil)

    expect { analyze }.to raise_error(described_class::InvalidAnalysis)
  end

  it "says when Claude declines" do
    stub_reply(text: nil, stop_reason: "refusal")

    expect { analyze }.to raise_error(described_class::InvalidAnalysis, /declined/)
  end

  it "says when the answer was cut off" do
    stub_reply(text: '{"summary": "The acc', stop_reason: "max_tokens")

    expect { analyze }.to raise_error(described_class::InvalidAnalysis, /cut off/)
  end

  it "lets a refused call because of the daily cap through" do
    allow(Ai).to receive(:config).and_return(Ai.config.merge(daily_call_cap: 0))

    expect { analyze }.to raise_error(Ai::CapReached)
    expect(a_request(:post, url)).not_to have_been_made
  end

  it "lets an API error through, after it was logged" do
    stub_request(:post, url).to_return(status: 500, body: { type: "error", error: { type: "api_error", message: "no" } }.to_json, headers: { "content-type" => "application/json" })

    expect { analyze }.to raise_error(Anthropic::Errors::InternalServerError)
    expect(AiCall.sole.status).to eq("error")
  end
end
