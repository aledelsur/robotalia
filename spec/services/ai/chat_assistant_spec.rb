require "rails_helper"

RSpec.describe Ai::ChatAssistant do
  let(:url) { "https://api.anthropic.com/v1/messages" }
  let(:account) { create(:account, name: "Private name", login: "1234567") }
  let(:session) { create(:session) }
  let(:exchange) { create(:chat_exchange, account:, session:, question: "How did February go?") }
  let(:robot) { create(:robot, account:, name: "Atlas EURUSD") }

  before do
    deposit(account, "2026-01-01 08:00", 1000)
    closed(account, "2026-01-15 12:00", 100, robot:, symbol: "EURUSD")
    closed(account, "2026-02-10 12:00", -40, robot:, symbol: "EURUSD", side: "sell")
    closed(account, "2026-02-11 12:00", 15, symbol: "US30")
    allow(Ai::Client).to receive(:instance).and_return(Anthropic::Client.new(api_key: "test-key", max_retries: 0))
  end

  def reply(content, stop_reason: "end_turn")
    {
      id: "msg_test", type: "message", role: "assistant", model: "claude-sonnet-5-5", stop_reason:, stop_sequence: nil, content:,
      usage: { input_tokens: 800, output_tokens: 120, cache_creation_input_tokens: nil, cache_read_input_tokens: nil }
    }
  end

  def text(string) = [ { type: "text", text: string } ]
  def tool_use(id, name, input) = { type: "tool_use", id:, name:, input: }
  def uses(*blocks) = reply(blocks, stop_reason: "tool_use")

  # Answers the calls in order, and keeps the body of each so a spec can read it.
  def stub_replies(*replies)
    @bodies = []
    queue = replies.dup
    stub_request(:post, url).to_return do |request|
      @bodies << JSON.parse(request.body)
      { status: 200, body: queue.shift.to_json, headers: { "content-type" => "application/json" } }
    end
  end

  def run = described_class.new(exchange).call

  it "answers a question that needs no tool" do
    stub_replies(reply(text("I can tell you about this account's trades.")))

    expect(run).to have_attributes(answer: "I can tell you about this account's trades.", tool_calls: [], model: "claude-sonnet-5-5")
    expect(AiCall.pluck(:feature, :status)).to eq([ %w[chat ok] ])
  end

  it "runs the tool Claude asks for, sends the result back and returns the final answer" do
    stub_replies(
      uses(tool_use("toolu_1", "metrics_for", { from: "2026-02-01", to: "2026-02-28" })),
      reply(text("In February the net profit was -25.0 USD over 2 trades."))
    )

    result = run

    expect(result.answer).to eq("In February the net profit was -25.0 USD over 2 trades.")
    expect(result.tool_calls).to eq([ { "name" => "metrics_for", "input" => { "from" => "2026-02-01", "to" => "2026-02-28" } } ])
    first, second = @bodies
    expect(first["messages"]).to eq([ { "role" => "user", "content" => "How did February go?" } ])
    expect(second["messages"].map { _1["role"] }).to eq(%w[user assistant user])
    expect(second["messages"][1]["content"].first).to include("type" => "tool_use", "id" => "toolu_1", "name" => "metrics_for")
    sent = second["messages"][2]["content"].first
    expect(sent).to include("type" => "tool_result", "tool_use_id" => "toolu_1")
    expect(JSON.parse(sent["content"]).dig("summary", "net_profit")).to eq("-25.0")
    expect(AiCall.count).to eq(2)
  end

  it "sends the tools, the instructions and what the account holds, and nothing that identifies it" do
    stub_replies(reply(text("Ok.")))
    run
    body = @bodies.first

    expect(body["tools"].map { _1["name"] }).to eq(%w[metrics_for breakdown_by_symbol trades_between])
    expect(body["system"]).to include("Use only numbers that a tool returned", "Write plain text, not Markdown", "do not re-open, re-check or correct them", "Symbols: EURUSD, US30.", "Robots: Atlas EURUSD.",
                                      "currency is USD", "from 2026-01-15 to 2026-02-11")
    expect(body.to_json).not_to include("Private name", "1234567")
    expect(body).not_to have_key("tool_choice")
    expect(body.dig("output_config", "effort")).to eq("low")
  end

  it "passes thinking blocks back unchanged with the tool request" do
    thinking = { type: "thinking", thinking: "", signature: "sig-abc" }
    stub_replies(uses(thinking, tool_use("toolu_1", "breakdown_by_symbol", {})), reply(text("EURUSD did best.")))

    run

    assistant = @bodies.second["messages"][1]["content"]
    expect(assistant.first).to include("type" => "thinking", "signature" => "sig-abc")
    expect(assistant.second).to include("type" => "tool_use")
  end

  it "runs several tools asked for in one reply and answers all of them together" do
    stub_replies(
      uses(tool_use("toolu_1", "breakdown_by_symbol", {}), tool_use("toolu_2", "trades_between", { from: "2026-02-01", to: "2026-02-28", limit: 1 })),
      reply(text("Done."))
    )

    result = run

    expect(result.tool_calls.map { _1["name"] }).to eq(%w[breakdown_by_symbol trades_between])
    expect(@bodies.second["messages"].last["content"].map { _1["tool_use_id"] }).to eq(%w[toolu_1 toolu_2])
  end

  it "tells Claude when a tool cannot answer, and lets it try again" do
    stub_replies(
      uses(tool_use("toolu_1", "metrics_for", { from: "March" })),
      uses(tool_use("toolu_2", "metrics_for", { from: "2026-03-01" })),
      reply(text("There are no trades from March."))
    )

    run

    error = @bodies.second["messages"].last["content"].first
    expect(error).to include("is_error" => true, "tool_use_id" => "toolu_1")
    expect(error["content"]).to match(/YYYY-MM-DD/)
    expect(@bodies.third["messages"].last["content"].first).not_to have_key("is_error")
  end

  it "tells Claude about a tool that does not exist" do
    stub_replies(uses(tool_use("toolu_1", "delete_trades", {})), reply(text("I cannot do that.")))

    expect(run.answer).to eq("I cannot do that.")
    expect(@bodies.second["messages"].last["content"].first).to include("is_error" => true)
    expect(@bodies.second["messages"].last["content"].first["content"]).to include("metrics_for, breakdown_by_symbol, trades_between")
  end

  it "keeps the last three finished exchanges of the conversation in the request" do
    4.times { |n| create(:chat_exchange, :completed, account:, session:, question: "Earlier #{n}", answer: "Answer #{n}") }
    create(:chat_exchange, :completed, account:, session:, question: "Earlier 4", answer: "Answer 4", tool_calls: [])
    create(:chat_exchange, :completed, account:, session: create(:session), question: "Someone else's", answer: "No")
    stub_replies(reply(text("Ok.")))

    run

    used = '(Tools used for this answer: metrics_for {"from":"2026-03-01","to":"2026-03-31"}.)'
    expect(@bodies.first["messages"].map { _1["content"] }).to eq([
      "Earlier 2", "Answer 2\n#{used}", "Earlier 3", "Answer 3\n#{used}", "Earlier 4", "Answer 4\n(No tools were used for this answer.)",
      "How did February go?"
    ])
  end

  it "stops asking for tools after four calls: the last one may not use them" do
    stub_replies(
      *Array.new(3) { |n| uses(tool_use("toolu_#{n}", "metrics_for", {})) },
      reply(text("This is what I found."))
    )

    expect(run.answer).to eq("This is what I found.")
    expect(@bodies.size).to eq(4)
    expect(@bodies[0..2].map { _1["tool_choice"] }).to all(be_nil)
    expect(@bodies.last["tool_choice"]).to eq("type" => "none")
    expect(@bodies.last["tools"]).to be_present
  end

  it "fails when Claude still asks for a tool on the last call" do
    stub_replies(*Array.new(3) { |n| uses(tool_use("toolu_#{n}", "metrics_for", {})) }, uses(tool_use("toolu_9", "metrics_for", {})))

    expect { run }.to raise_error(described_class::Failed, /did not give an answer/)
  end

  it "fails with a message when Claude declines, is cut off or says nothing" do
    stub_replies(reply([], stop_reason: "refusal"))
    expect { run }.to raise_error(described_class::Failed, /declined/)

    stub_replies(reply(text("The acc"), stop_reason: "max_tokens"))
    expect { run }.to raise_error(described_class::Failed, /cut off/)

    stub_replies(reply(text("  ")))
    expect { run }.to raise_error(described_class::Failed, /did not give an answer/)
  end

  it "lets the daily limit through when it is reached part-way, after the first call" do
    allow(Ai).to receive(:config).and_return(Ai.config.merge(daily_call_cap: 1))
    stub_replies(uses(tool_use("toolu_1", "metrics_for", {})), reply(text("Never sent.")))

    expect { run }.to raise_error(Ai::CapReached)
    expect(@bodies.size).to eq(1)
    expect(AiCall.pluck(:status)).to eq(%w[ok capped])
  end

  it "lets an API error through, after it was logged" do
    stub_request(:post, url).to_return(status: 500, body: { type: "error", error: { type: "api_error", message: "no" } }.to_json, headers: { "content-type" => "application/json" })

    expect { run }.to raise_error(Anthropic::Errors::InternalServerError)
    expect(AiCall.sole.status).to eq("error")
  end
end
