require "rails_helper"

RSpec.describe PerformanceAnalysis do
  let(:account) { create(:account) }
  let(:input) { Ai::PerformanceInput::Result.new(payload: { "currency" => "USD" }, digest: "abc123", filter_params: { "symbol" => "EURUSD" }) }

  describe ".request" do
    it "saves a queued analysis with the input and its filter" do
      analysis = described_class.request(account, input)

      expect(analysis).to be_queued.and be_persisted
      expect(analysis).to have_attributes(input: { "currency" => "USD" }, input_digest: "abc123", filter_params: { "symbol" => "EURUSD" })
    end

    %i[queued completed].each do |state|
      it "reuses a #{state} analysis of the same figures" do
        existing = create(:performance_analysis, *(state == :completed ? [ :completed ] : []), account:, input_digest: "abc123")

        expect { expect(described_class.request(account, input)).to eq(existing) }.not_to change(described_class, :count)
      end
    end

    it "starts a new one after a failed try" do
      failed = create(:performance_analysis, :failed, account:, input_digest: "abc123")

      expect(described_class.request(account, input)).to be_queued.and have_attributes(id: be > failed.id)
    end

    it "does not reuse another account's analysis" do
      create(:performance_analysis, :completed, input_digest: "abc123")

      expect { described_class.request(account, input) }.to change(described_class, :count).by(1)
    end

    it "returns the winner when two requests arrive at the same moment" do
      winner = create(:performance_analysis, account:, input_digest: "abc123")
      allow(described_class).to receive(:create!).and_raise(ActiveRecord::RecordNotUnique)
      allow(described_class).to receive(:active_for).and_return(nil, winner)

      expect(described_class.request(account, input)).to eq(winner)
    end
  end

  describe ".latest_for" do
    it "is the newest analysis of these figures, failed or not" do
      create(:performance_analysis, :completed, account:, input_digest: "abc123", created_at: 2.days.ago)
      newest = create(:performance_analysis, :failed, account:, input_digest: "abc123")
      create(:performance_analysis, :completed, account:, input_digest: "other")

      expect(described_class.latest_for(account, input)).to eq(newest)
    end

    it "is nil when the figures were never analyzed" do
      expect(described_class.latest_for(account, input)).to be_nil
    end
  end

  it "is finished once completed or failed" do
    expect(build(:performance_analysis)).not_to be_finished
    expect(build(:performance_analysis, :completed)).to be_finished
    expect(build(:performance_analysis, :failed)).to be_finished
  end
end
