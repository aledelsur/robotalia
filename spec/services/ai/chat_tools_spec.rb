require "rails_helper"

RSpec.describe Ai::ChatTools do
  let(:account) { create(:account, name: "Private name", broker: "Secret Broker", server: "Secret-Server", login: "1234567") }
  let(:robot) { create(:robot, account:, name: "Atlas EURUSD") }
  let(:tools) { described_class.new(account) }

  before do
    deposit(account, "2026-01-01 08:00", 1000)
    closed(account, "2026-01-15 12:00", 100, robot:, symbol: "EURUSD", comment: "SECRET-COMMENT")
    closed(account, "2026-02-10 12:00", -40, robot:, symbol: "EURUSD", side: "sell")
    closed(account, "2026-02-11 12:00", 15, symbol: "US30")
  end

  def run(name, input = {}) = JSON.parse(tools.call(name, input))

  describe "the definitions" do
    it "describe the three tools with their inputs" do
      expect(described_class::NAMES).to eq(%w[metrics_for breakdown_by_symbol trades_between])
      expect(described_class::DEFINITIONS.map { _1.fetch(:input_schema).fetch(:type) }.uniq).to eq([ "object" ])
      expect(described_class::DEFINITIONS.last.dig(:input_schema, :required)).to eq(%w[from to])
    end

    it "can be sent as JSON" do
      expect { JSON.generate(described_class::DEFINITIONS) }.not_to raise_error
    end
  end

  describe "metrics_for" do
    it "gives the headline figures and the months" do
      result = run("metrics_for")

      expect(result["currency"]).to eq("USD")
      expect(result["summary"]).to include("trades" => 3, "net_profit" => "75.0", "win_rate_percent" => "66.67", "profit_factor" => "2.88")
      expect(result["months"].map { _1["month"] }).to eq(%w[2026-01 2026-02])
    end

    it "narrows to a period, a symbol and a robot" do
      expect(run("metrics_for", from: "2026-02-01").dig("summary", "net_profit")).to eq("-25.0")
      expect(run("metrics_for", symbol: "US30").dig("summary", "net_profit")).to eq("15.0")
      expect(run("metrics_for", robot: "Atlas EURUSD").dig("summary", "net_profit")).to eq("60.0")
      expect(run("metrics_for", "from" => "2026-02-01", "to" => "2026-02-10").dig("summary", "trades")).to eq(1)
    end

    it "says so when nothing matches" do
      expect(run("metrics_for", symbol: "NOPE")).to eq("currency" => "USD", "trades" => 0, "note" => "No closed trades match this slice.")
    end

    it "tells Claude what is valid after a bad date or an unknown robot" do
      expect { run("metrics_for", from: "March") }.to raise_error(described_class::Error, /YYYY-MM-DD/)
      expect { run("metrics_for", robot: "Nobody") }.to raise_error(described_class::Error, /robots are Atlas EURUSD/)
    end
  end

  describe "breakdown_by_symbol" do
    it "gives one row for each symbol, best first" do
      rows = run("breakdown_by_symbol")["symbols"]

      expect(rows.map { _1.slice("name", "trades", "net_profit") }).to eq([
        { "name" => "EURUSD", "trades" => 2, "net_profit" => "60.0" }, { "name" => "US30", "trades" => 1, "net_profit" => "15.0" }
      ])
    end

    it "covers only the period asked for" do
      expect(run("breakdown_by_symbol", from: "2026-02-01")["symbols"].map { _1["name"] }).to eq(%w[US30 EURUSD])
    end
  end

  describe "trades_between" do
    it "lists the trades newest first, with only the allowed fields" do
      result = run("trades_between", from: "2026-01-01", to: "2026-02-28")

      expect(result).to include("currency" => "USD", "total_matching" => 3)
      expect(result["trades"].map { _1["net_profit"] }).to eq(%w[15.0 -40.0 100.0])
      expect(result["trades"].first.keys).to contain_exactly("closed_at", "symbol", "side", "volume", "net_profit", "robot")
      expect(result["trades"].second).to include("symbol" => "EURUSD", "side" => "sell", "robot" => "Atlas EURUSD", "closed_at" => "2026-02-10T12:00:00Z")
    end

    it "never includes a ticket, a comment, prices, or anything that identifies the account" do
      text = tools.call("trades_between", from: "2026-01-01", to: "2026-12-31")

      expect(text).not_to match(/position|ticket|comment|SECRET|price|stop_loss|take_profit|Private name|Secret Broker|Secret-Server|1234567/i)
    end

    it "filters by symbol and respects the limit" do
      expect(run("trades_between", from: "2026-01-01", to: "2026-12-31", symbol: "EURUSD")["total_matching"]).to eq(2)

      result = run("trades_between", from: "2026-01-01", to: "2026-12-31", limit: 1)
      expect(result["total_matching"]).to eq(3)
      expect(result["trades"].size).to eq(1)
    end

    it "returns at most 50 trades however many are asked for, and says how many matched" do
      60.times { |n| closed(account, "2026-03-01 12:00", n + 1, symbol: "SYM") }
      result = run("trades_between", from: "2026-03-01", to: "2026-03-01", limit: 500)

      expect(result["trades"].size).to eq(50)
      expect(result["total_matching"]).to eq(60)
    end

    it "uses 25 when no limit is given, and treats a bad limit as none" do
      30.times { closed(account, "2026-03-02 12:00", 1, symbol: "SYM") }

      expect(run("trades_between", from: "2026-03-02", to: "2026-03-02")["trades"].size).to eq(25)
      expect(run("trades_between", from: "2026-03-02", to: "2026-03-02", limit: "lots")["trades"].size).to eq(25)
    end

    it "needs both dates" do
      expect { run("trades_between", from: "2026-01-01") }.to raise_error(described_class::Error, /needs both from and to/)
    end

    it "never returns another account's trades" do
      other = create(:account)
      closed(other, "2026-01-20 12:00", 9999, symbol: "OTHER")

      expect(tools.call("trades_between", from: "2026-01-01", to: "2026-12-31")).not_to include("OTHER", "9999")
      expect(tools.call("metrics_for")).not_to include("9999")
    end
  end

  it "refuses a tool that does not exist, and names the real ones" do
    expect { run("delete_everything") }.to raise_error(described_class::Error, /metrics_for, breakdown_by_symbol, trades_between/)
    expect { run("call") }.to raise_error(described_class::Error, /no tool named call/)
  end

  it "accepts the input with symbol keys, as the SDK gives it" do
    expect(tools.call("metrics_for", { from: "2026-02-01" })).to include('"net_profit":"-25.0"')
  end
end
