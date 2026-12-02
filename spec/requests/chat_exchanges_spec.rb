require "rails_helper"

RSpec.describe "Ask Robotalia" do
  include ActiveJob::TestHelper

  let(:account) { create(:account, name: "Sample account") }

  def ask(question, to: account) = post(account_chat_path(to), params: { chat_exchange: { question: } })
  def conversation = response.parsed_body.at_css("[data-testid=conversation]")
  def my_session = Session.order(:id).last

  it "asks visitors to sign in" do
    get account_chat_path(account)
    expect(response).to redirect_to(new_session_path)

    expect { ask("Hello?") }.not_to change(ChatExchange, :count)
    expect(response).to redirect_to(new_session_path)
  end

  context "when signed in" do
    before { sign_in }

    it "links to the chat from the account page" do
      deposit(account, "2026-01-01 08:00", 1000)
      closed(account, "2026-01-15 12:00", 100)
      get account_path(account)

      expect(response.parsed_body.at_css("a[href='#{account_chat_path(account)}']").text).to eq("Ask Robotalia")
    end

    it "shows an empty conversation, a form, and says it is AI and not advice" do
      get account_chat_path(account)

      expect(response.parsed_body.at_css("h1").text).to eq("Ask Robotalia")
      expect(response.body).to include("AI-generated, not financial advice")
      expect(response.parsed_body.at_css("[data-testid=empty-conversation]")).to be_present
      expect(response.parsed_body.at_css("form[action='#{account_chat_path(account)}'] textarea[name='chat_exchange[question]']")["maxlength"]).to eq("500")
    end

    it "saves the question, starts one job and shows it running, listening for the answer" do
      expect { ask("Which symbol lost the most?") }.to have_enqueued_job(ChatAnswerJob).once

      expect(response).to redirect_to(account_chat_path(account))
      expect(ChatExchange.sole).to be_queued.and have_attributes(account:, session: my_session, question: "Which symbol lost the most?")
      follow_redirect!
      expect(conversation.at_css("[data-testid=question]").text).to eq("Which symbol lost the most?")
      expect(conversation.text).to include("Looking at the figures")
      expect(response.parsed_body.at_css("form[action='#{account_chat_path(account)}']")).to be_nil
      expect(response.body).to include("turbo-cable-stream-source", "You can ask the next question once this one is answered")
    end

    it "shows the answer and what Claude looked at once it is ready" do
      ask("How did March go?")
      ChatExchange.sole.update!(build(:chat_exchange, :completed).slice(:status, :answer, :tool_calls, :model))
      get account_chat_path(account)

      expect(conversation.at_css("[data-testid=answer]").text).to eq("Net profit in March was 120.5 USD over 4 trades.")
      expect(conversation.at_css("[data-testid=tools-used]").text.squish).to eq("Looked at: Figures (from 2026-03-01, to 2026-03-31)")
      expect(response.parsed_body.at_css("form[action='#{account_chat_path(account)}']")).to be_present
    end

    it "shows why an answer failed, and lets the user ask again" do
      ask("How did March go?")
      ChatExchange.sole.update!(status: "failed", error_message: Ai::CapReached.new.message)
      get account_chat_path(account)

      expect(conversation.at_css("[role=alert]").text).to eq(Ai::CapReached.new.message)
      expect { ask("Try again") }.to have_enqueued_job(ChatAnswerJob).once
    end

    it "does not take a second question while one is being answered" do
      ask("First question")

      expect { ask("Second question") }.not_to have_enqueued_job
      expect(response).to redirect_to(account_chat_path(account))
      expect(flash[:alert]).to eq("Wait for the answer to your last question first.")
      expect(ChatExchange.count).to eq(1)
    end

    it "handles two questions arriving at the same moment" do
      allow_any_instance_of(ChatExchange).to receive(:save).and_raise(ActiveRecord::RecordNotUnique)

      expect { ask("Quick") }.not_to have_enqueued_job
      expect(flash[:alert]).to eq("Wait for the answer to your last question first.")
    end

    it "refuses an empty question and one that is too long" do
      expect { ask("   ") }.not_to change(ChatExchange, :count)
      expect(flash[:alert]).to eq("Your question can't be blank.")

      expect { ask("a" * 501) }.not_to change(ChatExchange, :count)
      expect(flash[:alert]).to eq("Your question is too long (maximum is 500 characters).")
      expect { ask("a" * 500) }.to change(ChatExchange, :count).by(1)
    end

    it "shows the question as text, never as markup" do
      ask("<script>alert(1)</script> <b>bold</b>")
      get account_chat_path(account)

      expect(conversation.at_css("script, b")).to be_nil
      expect(conversation.at_css("[data-testid=question]").text).to eq("<script>alert(1)</script> <b>bold</b>")
    end

    it "keeps the conversations of different accounts and of other sign-ins apart" do
      other_account = create(:account, name: "Other account")
      ChatExchange.create!(account: other_account, session: my_session, question: "About the other account")
      ChatExchange.create!(account:, session: create(:session), question: "Someone else's question")
      ask("My question")
      get account_chat_path(account)

      expect(conversation.text).to include("My question")
      expect(conversation.text).not_to include("About the other account", "Someone else's question")
    end

    it "deletes the conversation when the user signs out" do
      ask("A question")

      expect { delete session_path }.to change(ChatExchange, :count).by(-1)
    end
  end

  context "when signed in as the demo user" do
    let(:demo) { create(:account, demo: true) }

    before { sign_in create(:user, :demo) }

    it "can ask about a demo account" do
      expect { ask("Hello?", to: demo) }.to have_enqueued_job(ChatAnswerJob)
      expect(ChatExchange.sole.account).to eq(demo)
    end

    it "cannot open or ask about a real account" do
      get account_chat_path(account)
      expect(response).to have_http_status(:not_found)

      expect { ask("Hello?") }.not_to change(ChatExchange, :count)
      expect(response).to have_http_status(:not_found)
    end
  end
end
