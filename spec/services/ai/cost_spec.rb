require "rails_helper"

RSpec.describe Ai::Cost do
  def cost(model: "claude-sonnet-5-5", input_tokens: 0, output_tokens: 0, **cache)
    described_class.new(model:, input_tokens:, output_tokens:, **cache).call
  end

  it "prices input and output tokens per million" do
    expect(cost(input_tokens: 1_000, output_tokens: 500)).to eq(BigDecimal("0.007"))
  end

  it "prices cache writes and reads at their own rates" do
    expect(cost(cache_creation_input_tokens: 1_000_000, cache_read_input_tokens: 1_000_000)).to eq(BigDecimal("2.6"))
  end

  it "uses the long prompt prices only above the threshold" do
    expect(cost(model: "claude-haiku-5-5", input_tokens: 100_000)).to eq(BigDecimal("0.01"))
    expect(cost(model: "claude-haiku-5-5", input_tokens: 100_001)).to eq(BigDecimal("0.050001"))
  end

  it "has a price for every configured model" do
    Ai.config.fetch(:models).each_value do |model|
      expect { cost(model:, input_tokens: 1) }.not_to raise_error
    end
  end

  it "refuses a model without a price" do
    expect { cost(model: "unknown-model") }.to raise_error(KeyError)
  end
end
