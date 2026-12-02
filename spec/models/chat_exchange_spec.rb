require "rails_helper"

RSpec.describe ChatExchange do
  let(:account) { create(:account) }
  let(:session) { create(:session) }

  def exchange(*traits, **attributes) = create(:chat_exchange, *traits, account:, session:, **attributes)

  it "needs a question of at most 500 characters, and trims it" do
    expect(build(:chat_exchange, question: "  How is it?  ")).to be_valid.and have_attributes(question: "How is it?")
    expect(build(:chat_exchange, question: "   ")).not_to be_valid
    expect(build(:chat_exchange, question: "a" * 501)).not_to be_valid
    expect(build(:chat_exchange, question: "a" * 500)).to be_valid
  end

  it "is finished once completed or failed" do
    expect(build(:chat_exchange)).not_to be_finished
    expect(build(:chat_exchange, :completed)).to be_finished
    expect(build(:chat_exchange, :failed)).to be_finished
  end

  it "allows only one question in flight for a conversation" do
    exchange
    expect { exchange }.to raise_error(ActiveRecord::RecordNotUnique)
    expect { create(:chat_exchange, account:, session: create(:session)) }.not_to raise_error
    expect { create(:chat_exchange, session:, account: create(:account)) }.not_to raise_error
  end

  it "allows a new question once the last one is finished" do
    exchange(:completed)
    exchange(:failed)

    expect { exchange }.not_to raise_error
  end

  describe "#history" do
    it "is the last three finished exchanges before this one, oldest first, from the same conversation" do
      old = Array.new(4) { |n| exchange(:completed, question: "Question #{n}") }
      exchange(:failed, question: "Failed one")
      create(:chat_exchange, :completed, account:, session: create(:session), question: "Someone else's")
      create(:chat_exchange, :completed, session:, account: create(:account), question: "Another account")
      current = exchange(question: "Now")

      expect(current.history.map(&:question)).to eq([ "Question 1", "Question 2", "Question 3" ])
      expect(old.first.history).to be_empty
    end
  end

  it "is deleted with its session and its account" do
    exchange(:completed)

    expect { session.destroy }.to change(described_class, :count).by(-1)

    other = create(:chat_exchange, :completed)
    expect { other.account.destroy }.to change(described_class, :count).by(-1)
  end
end
