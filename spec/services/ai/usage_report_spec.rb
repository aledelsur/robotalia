require "rails_helper"

RSpec.describe Ai::UsageReport do
  subject(:report) { described_class.new.call }

  it "has no rows or total without calls" do
    expect(report).to have_attributes(rows: [], total: nil, used_today: 0, daily_cap: 50)
  end

  it "adds up each feature and the total" do
    create(:ai_call, latency_ms: 1_000, cache_read_input_tokens: 300)
    create(:ai_call, :error, latency_ms: 200)
    create(:ai_call, :capped)
    create(:ai_call, feature: "chat", latency_ms: 300)

    analysis, chat = report.rows.sort_by(&:feature)
    expect(analysis).to have_attributes(feature: "analysis", calls: 2, input_tokens: 1_300, output_tokens: 200,
                                        cost_usd: BigDecimal("0.004"), average_latency_ms: 600, errors: 1, capped: 1)
    expect(chat).to have_attributes(feature: "chat", calls: 1, errors: 0, capped: 0)
    expect(report.total).to have_attributes(calls: 3, input_tokens: 2_300, cost_usd: BigDecimal("0.008"),
                                            average_latency_ms: 500, errors: 1, capped: 1)
  end

  it "covers the last 30 days, today included" do
    first_day = 29.days.ago.beginning_of_day
    create(:ai_call, created_at: first_day)
    create(:ai_call, created_at: first_day - 1.second)

    expect(report.total.calls).to eq(1)
  end

  it "has no latency for a feature with only refused calls" do
    create(:ai_call, :capped)

    expect(report.rows.sole).to have_attributes(calls: 0, average_latency_ms: nil)
  end
end
