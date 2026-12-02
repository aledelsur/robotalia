require "rails_helper"

RSpec.describe Ai::PerformanceInput do
  let(:account) { create(:account, name: "Private name", broker: "Secret Broker", server: "Secret-Server", login: "1234567") }
  let(:robot) { create(:robot, account:, name: "Model 3 · EURUSD") }

  before do
    deposit(account, "2026-01-01 08:00", 1000)
    closed(account, "2026-01-15 12:00", 100, robot:, symbol: "EURUSD")
    closed(account, "2026-02-10 12:00", -40, robot:, symbol: "EURUSD", side: "sell")
    closed(account, "2026-02-11 12:00", 15, symbol: "US30")
  end

  def input(**filter)
    filter = Metrics::Filter.new(account:, **filter)
    described_class.new(filter, Metrics::Dashboard.new(filter).call).call
  end

  it "holds the account's calculated figures as rounded text" do
    payload = input.payload

    expect(payload).to include("currency" => "USD", "view" => { "from" => nil, "to" => nil, "symbol" => nil, "robot" => nil })
    expect(payload["summary"]).to include(
      "trades" => 3, "wins" => 2, "losses" => 1, "break_even" => 0, "net_profit" => "75.0", "win_rate_percent" => "66.67",
      "profit_factor" => "2.88", "return_percent" => "7.5", "expectancy" => "25.0", "largest_win" => "100.0",
      "largest_loss" => "-40.0", "longest_losing_streak" => 1, "max_drawdown" => "40.0"
    )
  end

  it "lists the months, symbols and robots with their long and short sides" do
    payload = input.payload

    expect(payload["months"].map { _1.slice("month", "trades", "net_profit") }).to eq([
      { "month" => "2026-01", "trades" => 1, "net_profit" => "100.0" },
      { "month" => "2026-02", "trades" => 2, "net_profit" => "-25.0" }
    ])
    expect(payload["symbols"].map { _1["name"] }).to eq(%w[EURUSD US30])
    robots = payload["robots"]
    expect(robots.map { _1["name"] }).to eq([ "Model 3 · EURUSD", "No robot" ])
    expect(robots.first["sides"].map { _1.slice("side", "net_profit") }).to eq([
      { "side" => "Long", "net_profit" => "100.0" }, { "side" => "Short", "net_profit" => "-40.0" }
    ])
  end

  it "leaves out anything that identifies the account or a single trade" do
    text = input.payload.to_json

    expect(text).not_to include("Private name", "Secret Broker", "Secret-Server", "1234567", "position", "ticket")
    expect(text).not_to match(/"(login|broker|server|name":"Private)/)
  end

  it "says which part of the account the figures cover, and keeps the filter to repeat it" do
    result = input(from: Date.new(2026, 2, 1), symbol: "EURUSD", robot_id: robot.id)

    expect(result.payload["view"]).to eq("from" => "2026-02-01", "to" => nil, "symbol" => "EURUSD", "robot" => "Model 3 · EURUSD")
    expect(result.filter_params).to eq("from" => "2026-02-01", "symbol" => "EURUSD", "robot_id" => robot.id)
    expect(result.payload["summary"]["net_profit"]).to eq("-40.0")
  end

  it "shows a figure that is not defined as null" do
    payload = input(symbol: "US30").payload

    expect(payload["summary"]).to include("profit_factor" => nil, "average_loss" => nil, "largest_loss" => nil)
  end

  it "gives the same digest for the same figures and another when they change" do
    digest = input.digest

    expect(input.digest).to eq(digest).and match(/\A\h{64}\z/)
    closed(account, "2026-02-12 12:00", 5, symbol: "US30")
    expect(input.digest).not_to eq(digest)
  end

  it "stops at 25 rows and 36 months, and says how many it left out" do
    30.times { |n| closed(account, "2026-03-01 12:00", n + 1, symbol: "SYM#{n}") }
    40.times { |n| closed(account, (Time.utc(2027, 1, 15) + n.months).to_s, 1, symbol: "EURUSD") }
    payload = input.payload

    expect(payload["symbols"].size).to eq(25)
    expect(payload["symbols_omitted"]).to eq(7)
    expect(payload["months"].size).to eq(36)
    # January to March 2026, then 40 months from January 2027.
    expect(payload["months_omitted"]).to eq(7)
    expect(payload).not_to have_key("robots_omitted")
  end
end
