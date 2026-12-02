require "rails_helper"

# Runs the real Ai::PerformanceAnalyst on three fixed accounts (spec/support/eval_accounts.rb)
# and checks what Claude wrote: a valid analysis, only numbers that were in its figures, and
# no field names from the data.
#
# Claude's answers are replayed from spec/cassettes/analyst, so these run offline and without a
# key. A cassette only matches the exact request, so if the prompt, the schema or the figures
# change, replay fails and asks for a new recording. Delete the old ones and record again:
#
#   rm spec/cassettes/analyst/*.yml && VCR_RECORD=1 bundle exec rspec spec/evals
#
# Recording makes real calls (about a cent each) with the key from ANTHROPIC_API_KEY or the
# credentials. Read the new answers before committing them: if one fails here, the prompt needs
# work, which is what these are for.
#
# Limits: one recorded answer per account, not a sample; replay checks that answer and not a live
# call; and the number check works on digits only (see GroundingCheck).
RSpec.describe "Performance analyst evals" do
  RERECORDING = ENV["VCR_RECORD"].present?

  before do
    key = RERECORDING ? Ai::Client.api_key : "test-key"
    allow(Ai::Client).to receive(:instance).and_return(Anthropic::Client.new(api_key: key, max_retries: 0))
  end

  def analyze(name, input)
    VCR.use_cassette("analyst/#{name}", match_requests_on: %i[method uri body]) do
      Ai::PerformanceAnalyst.new(input.payload).call.fetch(:result)
    end
  rescue Anthropic::Errors::APIConnectionError => error
    # The SDK wraps the error VCR raises when no recording matches the request.
    raise unless error.cause.is_a?(VCR::Errors::UnhandledHTTPRequestError)

    raise "The recorded answer for #{name} no longer matches what the analyst sends (the prompt, the schema " \
          "or the figures changed). Record it again: rm spec/cassettes/analyst/*.yml && VCR_RECORD=1 bundle exec rspec spec/evals"
  end

  EvalAccounts::SETS.each_key do |name|
    describe name do
      let(:input) { eval_input(build_eval_account(name)) }
      let(:analysis) { analyze(name, input) }

      it "is a valid analysis" do
        expect(analysis.keys).to contain_exactly("summary", *Ai::PerformanceAnalyst::LISTS)
        expect(GroundingCheck.texts(analysis)).to all(be_present)
      end

      it "quotes figures, and only figures it was given" do
        expect(GroundingCheck.numbers_in(GroundingCheck.texts(analysis).join(" "))).not_to be_empty
        expect(GroundingCheck.ungrounded(input.payload, analysis).map { _1.to_s("F") }).to be_empty
      end

      it "uses plain words, not the names of fields" do
        expect(GroundingCheck.field_names(analysis)).to be_empty
      end
    end
  end

  describe "no_losses" do
    it "does not turn figures that are not defined into numbers" do
      analysis = analyze("no_losses", eval_input(build_eval_account("no_losses")))
      text = GroundingCheck.texts(analysis).join(" ")

      # A number straight after the name, such as "a profit factor of 3.5", would be invented.
      expect(text).not_to match(/(profit factor|average loss)( of| is| was| at)? *-?\d/i)
    end

    it "is built with the figures not defined" do
      summary = eval_input(build_eval_account("no_losses")).payload["summary"]

      expect(summary).to include("profit_factor" => nil, "average_loss" => nil, "losses" => 0)
    end
  end
end
