require "rails_helper"

RSpec.describe ChatExchangesHelper do
  it "says in words which tool was used and with what" do
    expect(helper.tool_summary("name" => "metrics_for", "input" => { "from" => "2026-03-01", "to" => "2026-03-31" })).to eq("Figures (from 2026-03-01, to 2026-03-31)")
    expect(helper.tool_summary("name" => "breakdown_by_symbol", "input" => {})).to eq("Breakdown by symbol (all closed trades)")
    expect(helper.tool_summary("name" => "trades_between", "input" => { "symbol" => "EURUSD", "limit" => 5 })).to eq("Trades (symbol EURUSD, limit 5)")
  end

  it "lists the arguments in a fixed order, whatever order they were stored in" do
    expect(helper.tool_summary("name" => "trades_between", "input" => { "limit" => 5, "to" => "2026-03-31", "symbol" => "US30", "from" => "2026-03-01" }))
      .to eq("Trades (from 2026-03-01, to 2026-03-31, symbol US30, limit 5)")
  end

  it "does not fail on a tool it does not know" do
    expect(helper.tool_summary("name" => "other_tool", "input" => nil)).to eq("Other tool (all closed trades)")
  end
end
