require "rails_helper"

RSpec.describe "Performance analyses" do
  include ActiveJob::TestHelper

  let(:account) { create(:account) }

  before do
    deposit(account, "2026-01-01 08:00", 1000)
    closed(account, "2026-01-15 12:00", 100, symbol: "EURUSD")
    closed(account, "2026-02-10 12:00", -40, symbol: "US30")
  end

  def analyze(**filter) = post account_analyses_path(account), params: filter
  def panel = response.parsed_body.at_css("[data-testid=analysis]")

  it "asks visitors to sign in" do
    expect { analyze }.not_to change(PerformanceAnalysis, :count)
    expect(response).to redirect_to(new_session_path)
  end

  context "when signed in" do
    before { sign_in }

    it "offers the analysis, labelled as AI and not advice" do
      get account_path(account, symbol: "EURUSD")

      expect(panel.text).to include("AI analysis", "Not financial advice", "Generate AI analysis")
      form = panel.at_css("form")
      expect(form["action"]).to eq(account_analyses_path(account))
      expect(form.css("input[type=hidden]").to_h { [ _1["name"], _1["value"] ] }).to include("symbol" => "EURUSD")
    end

    it "queues one analysis of the figures on screen and shows it running" do
      expect { analyze(symbol: "EURUSD") }.to have_enqueued_job(PerformanceAnalysisJob).once

      expect(response).to redirect_to(account_path(account, symbol: "EURUSD"))
      expect(PerformanceAnalysis.sole).to be_queued.and have_attributes(account:, filter_params: { "symbol" => "EURUSD" })
      follow_redirect!
      expect(panel.text).to include("Analyzing")
      expect(panel.at_css("form")).to be_nil
      expect(response.body).to include("turbo-cable-stream-source")
    end

    it "shows a finished analysis and does not call Claude again for the same figures" do
      analyze
      PerformanceAnalysis.sole.update!(build(:performance_analysis, :completed).slice(:status, :result, :model))

      expect { analyze }.not_to have_enqueued_job
      expect { analyze }.not_to change(PerformanceAnalysis, :count)

      follow_redirect!
      expect(panel.at_css("[data-testid=analysis-summary]").text).to eq("The account made a small profit over three trades.")
      expect(panel.css("h3").map(&:text)).to eq([ "Strengths", "Risks", "Unusual patterns", "Suggestions" ])
      expect(panel.text).to include("Net profit is positive.", "claude-sonnet-5-5")
      expect(panel.at_css("form")).to be_nil
    end

    it "analyzes again once the figures have changed" do
      analyze
      PerformanceAnalysis.sole.update!(build(:performance_analysis, :completed).slice(:status, :result, :model))
      closed(account, "2026-02-12 12:00", 5)

      get account_path(account)
      expect(panel.text).to include("Generate AI analysis")
      expect { analyze }.to have_enqueued_job(PerformanceAnalysisJob).once
      expect(PerformanceAnalysis.count).to eq(2)
    end

    it "keeps analyses of different filters apart" do
      analyze(symbol: "EURUSD")

      expect { analyze(symbol: "US30") }.to change(PerformanceAnalysis, :count).by(1)
    end

    it "shows why an analysis failed and lets the user try again" do
      analyze
      PerformanceAnalysis.sole.update!(status: "failed", error_message: Ai::CapReached.new.message)

      get account_path(account)
      expect(panel.at_css("[role=alert]").text).to eq(Ai::CapReached.new.message)
      expect(panel.at_css("button").text).to eq("Try again")

      expect { analyze }.to have_enqueued_job(PerformanceAnalysisJob).once
      expect(PerformanceAnalysis.count).to eq(2)
    end

    it "does not start an analysis when no trades match" do
      expect { analyze(symbol: "NOPE") }.not_to have_enqueued_job
      expect(response).to redirect_to(account_path(account, symbol: "NOPE"))
      expect(flash[:alert]).to eq("No closed trades match these filters.")
      expect(PerformanceAnalysis.count).to eq(0)
    end

    it "offers no analysis for an account without trades" do
      empty = create(:account)
      get account_path(empty)

      expect(response.body).to include("no closed trades yet")
      expect(panel).to be_nil
    end

    it "shows no analysis when no trades match the filters" do
      get account_path(account, symbol: "NOPE")

      expect(response.body).to include("No closed trades match these filters.")
      expect(panel).to be_nil
    end
  end

  context "when signed in as the demo user" do
    let(:demo) { create(:account, demo: true) }

    before do
      sign_in create(:user, :demo)
      deposit(demo, "2026-01-01 08:00", 1000)
      closed(demo, "2026-01-15 12:00", 10)
    end

    it "can analyze a demo account" do
      expect { post account_analyses_path(demo) }.to have_enqueued_job(PerformanceAnalysisJob)
      expect(PerformanceAnalysis.sole.account).to eq(demo)
    end

    it "cannot analyze a real account" do
      expect { analyze }.not_to change(PerformanceAnalysis, :count)
      expect(response).to have_http_status(:not_found)
    end
  end
end
