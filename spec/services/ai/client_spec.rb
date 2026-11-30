require "rails_helper"

RSpec.describe Ai::Client do
  before do
    described_class.reset!
    allow(ENV).to receive(:[]).and_call_original
  end

  after { described_class.reset! }

  def keys(env:, credentials:)
    allow(ENV).to receive(:[]).with("ANTHROPIC_API_KEY").and_return(env)
    allow(Rails.application.credentials).to receive(:dig).with(:anthropic, :api_key).and_return(credentials)
  end

  it "prefers the key in ENV" do
    keys env: "env-key", credentials: "credentials-key"

    expect(described_class.api_key).to eq("env-key")
  end

  it "falls back to the key in credentials" do
    keys env: "", credentials: "credentials-key"

    expect(described_class.api_key).to eq("credentials-key")
  end

  it "says what to set when there is no key" do
    keys env: nil, credentials: nil

    expect { described_class.instance }.to raise_error(Ai::Client::MissingApiKey, /ANTHROPIC_API_KEY/)
  end

  it "builds the SDK client once" do
    keys env: "env-key", credentials: nil

    expect(described_class.instance).to be_a(Anthropic::Client).and equal(described_class.instance)
  end
end
