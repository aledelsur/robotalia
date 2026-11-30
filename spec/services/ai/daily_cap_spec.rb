require "rails_helper"

RSpec.describe Ai::DailyCap do
  subject(:cap) { described_class.new }

  before { allow(Ai).to receive(:config).and_return(Ai.config.merge(daily_call_cap: 2)) }

  it "is open below the limit" do
    create(:ai_call)

    expect(cap).not_to be_reached
  end

  it "is reached at the limit, failed calls included" do
    create(:ai_call)
    create(:ai_call, :error)

    expect(cap).to be_reached
  end

  it "ignores refused calls and earlier days" do
    create(:ai_call)
    create(:ai_call, :capped)
    create(:ai_call, created_at: Time.current.beginning_of_day - 1.second)

    expect(cap.used).to eq(1)
  end
end
