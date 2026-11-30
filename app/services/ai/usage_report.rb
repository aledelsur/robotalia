module Ai
  # Totals of the logged calls over the last DAYS days, today included.
  class UsageReport
    DAYS = 30

    Row = Data.define(:feature, :calls, :input_tokens, :output_tokens, :cost_usd, :average_latency_ms, :errors, :capped)
    Report = Data.define(:rows, :total, :used_today, :daily_cap)

    # Input tokens include the ones written to and read from the prompt cache.
    COLUMNS = [
      "COUNT(*) FILTER (WHERE status <> 'capped')",
      "COALESCE(SUM(input_tokens + cache_creation_input_tokens + cache_read_input_tokens), 0)",
      "COALESCE(SUM(output_tokens), 0)",
      "COALESCE(SUM(cost_usd), 0)",
      "ROUND(AVG(latency_ms))",
      "COUNT(*) FILTER (WHERE status = 'error')",
      "COUNT(*) FILTER (WHERE status = 'capped')"
    ].map { Arel.sql(_1) }.freeze

    def call
      cap = DailyCap.new
      rows = calls.group(:feature).order(:feature).pluck(:feature, *COLUMNS).map { row(*_1) }

      Report.new(rows:, total: (row("Total", *calls.pick(*COLUMNS)) if rows.any?), used_today: cap.used, daily_cap: cap.limit)
    end

    private
      def calls
        AiCall.where(created_at: (DAYS - 1).days.ago.beginning_of_day..)
      end

      def row(feature, calls, input_tokens, output_tokens, cost_usd, latency, errors, capped)
        Row.new(feature:, calls:, input_tokens:, output_tokens:, cost_usd:, average_latency_ms: latency&.to_i, errors:, capped:)
      end
  end
end
