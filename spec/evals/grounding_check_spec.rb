require "rails_helper"

# The evals are only worth anything if this check is right, so it is tested on its own.
RSpec.describe GroundingCheck do
  let(:figures) do
    {
      "currency" => "USD",
      "months" => [ { "month" => "2026-08", "net_profit" => "-791.57", "return_percent" => "-5.94" } ],
      "summary" => { "trades" => 622, "net_profit" => "979.52", "profit_factor" => "1.05", "max_drawdown" => "1780.97", "average_loss" => nil }
    }
  end

  def analysis(summary: "", **lists)
    { "summary" => summary, "strengths" => [], "risks" => [], "unusual_patterns" => [], "suggestions" => [] }.merge(lists.transform_keys(&:to_s))
  end

  describe ".ungrounded" do
    it "finds nothing wrong with an answer that only quotes the figures" do
      answer = analysis(
        summary: "Net profit was 979.52 USD over 622 trades, with a profit factor of 1.05.",
        risks: [ "August 2026 lost 791.57, a return of -5.94%.", "The maximum drawdown was 1,780.97 USD." ]
      )

      expect(described_class.ungrounded(figures, answer)).to be_empty
    end

    it "flags a number that is not in the figures" do
      answer = analysis(summary: "Net profit was 980.00 USD.")

      expect(described_class.ungrounded(figures, answer)).to eq([ BigDecimal("980") ])
    end

    it "flags a count that Claude worked out itself" do
      answer = analysis(strengths: [ "5 of 9 months were profitable." ])

      expect(described_class.ungrounded(figures, answer)).to contain_exactly(5, 9)
    end

    it "flags a number rounded differently from the figure" do
      answer = analysis(summary: "The profit factor was 1.1 and net profit 979.5.")

      expect(described_class.ungrounded(figures, answer)).to contain_exactly(BigDecimal("1.1"), BigDecimal("979.5"))
    end

    it "flags a made-up number in any of the lists" do
      %i[strengths risks unusual_patterns suggestions].each do |list|
        expect(described_class.ungrounded(figures, analysis(list => [ "Look at the 42 trades." ]))).to eq([ 42 ])
      end
    end

    it "compares values, so 50 and 50.0 are the same and a sign is ignored" do
      expect(described_class.ungrounded({ "win_rate" => "50.0", "loss" => "-12" }, analysis(summary: "Win rate 50 and a loss of 12."))).to be_empty
    end

    it "accepts the year and month of a month in the figures" do
      expect(described_class.ungrounded(figures, analysis(summary: "August 2026 was weak, see 2026-08."))).to be_empty
    end

    it "accepts figures given as a JSON string" do
      expect(described_class.ungrounded(JSON.generate(figures), analysis(summary: "979.52"))).to be_empty
    end

    it "does not mistake a number after a comma for part of it" do
      expect(described_class.ungrounded(figures, analysis(summary: "Trades 622, profit 979.52"))).to be_empty
    end
  end

  describe ".field_names" do
    it "finds names from the data in the text" do
      answer = analysis(summary: "A return_percent of 8.16 and max_drawdown_percent of 13.06.", risks: [ "Fine." ])

      expect(described_class.field_names(answer)).to eq(%w[return_percent max_drawdown_percent])
    end

    it "finds none in plain words" do
      expect(described_class.field_names(analysis(summary: "A return of 8.16% and a maximum drawdown of 13.06%."))).to be_empty
    end
  end

  it "knows the four lists the analyst writes" do
    expect(Ai::PerformanceAnalyst::LISTS).to eq(%w[strengths risks unusual_patterns suggestions])
  end
end
