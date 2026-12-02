require "rails_helper"

# The cassettes are committed to a public repo, so a new recording must not bring in anything
# that identifies the account or the request. spec/support/vcr.rb strips the known headers;
# this fails if a recording still holds one, or anything that looks like a key or an id.
RSpec.describe "Analyst cassettes" do
  files = Rails.root.glob("spec/cassettes/analyst/*.yml")

  it "has one for each fixed account" do
    expect(files.map { _1.basename(".yml").to_s }).to match_array(EvalAccounts::SETS.keys)
  end

  files.each do |file|
    it "keeps nothing identifying in #{file.basename}" do
      text = file.read

      expect(text).not_to match(/sk-ant|wrkspc|org-|api[-_]key|authorization|cookie|organization|workspace|request-id|traceresponse|cf-ray/i)
    end
  end
end
