module Ai
  # What Claude is told about one view of an account: Robotalia's own calculated figures
  # and nothing else. There is no login, broker, server, account name or single trade in it.
  # Money and rates are rounded to text, so the same figures always give the same digest.
  class PerformanceInput
    Result = Data.define(:payload, :digest, :filter_params)

    MAX_MONTHS = 36
    MAX_ROWS = 25

    def initialize(filter, dashboard)
      @filter = filter
      @dashboard = dashboard
    end

    def call
      payload = JSON.parse(JSON.generate(figures))

      Result.new(payload:, digest: Digest::SHA256.hexdigest(JSON.generate(payload)), filter_params: @filter.to_params.stringify_keys)
    end

    private
      def figures
        {
          currency: @filter.account.currency,
          view: view,
          summary: summary,
          months: months,
          months_omitted: omitted(@dashboard.months, MAX_MONTHS),
          symbols: rows(@dashboard.symbols),
          symbols_omitted: omitted(@dashboard.symbols, MAX_ROWS),
          robots: rows(@dashboard.robots),
          robots_omitted: omitted(@dashboard.robots, MAX_ROWS)
        }.reject { |key, value| key.end_with?("_omitted") && value.zero? }
      end

      # Which part of the account these figures cover. A missing date means no limit.
      def view
        {
          from: @filter.from&.iso8601,
          to: @filter.to&.iso8601,
          symbol: @filter.symbol,
          robot: (@filter.account.robots.find_by(id: @filter.robot_id)&.name if @filter.robot_id)
        }
      end

      def summary
        summary, curve = @dashboard.summary, @dashboard.curve

        tally(summary.tally).merge(
          break_even: summary.break_even,
          return_percent: percent(summary.return_rate),
          expectancy: amount(summary.expectancy),
          average_win: amount(summary.average_win),
          average_loss: amount(summary.average_loss),
          largest_win: amount(summary.largest_win),
          largest_loss: amount(summary.largest_loss),
          longest_losing_streak: summary.longest_losing_streak,
          max_drawdown: amount(curve.max_drawdown),
          max_drawdown_percent: percent(curve.max_drawdown_rate)
        )
      end

      def months
        @dashboard.months.last(MAX_MONTHS).map do |month|
          { month: month.month.strftime("%Y-%m"), trades: month.trades, net_profit: amount(month.net_profit), return_percent: percent(month.return_rate) }
        end
      end

      # Most profitable first, as the dashboard lists them.
      def rows(breakdown)
        breakdown.first(MAX_ROWS).map do |row|
          figures = { name: row.name }.merge(tally(row.tally))
          row.sides.any? ? figures.merge(sides: row.sides.map { |side| { side: side.name }.merge(tally(side.tally)) }) : figures
        end
      end

      def tally(tally)
        {
          trades: tally.trades, wins: tally.wins, losses: tally.losses,
          net_profit: amount(tally.net_profit), win_rate_percent: percent(tally.win_rate), profit_factor: ratio(tally.profit_factor)
        }
      end

      def omitted(rows, limit)
        [ rows.size - limit, 0 ].max
      end

      # nil stays nil: the figure is not defined, such as a profit factor without losses.
      def amount(value)
        round(value, 2)
      end

      def percent(rate)
        round(rate && rate * 100, 2)
      end

      def ratio(value)
        round(value, 2)
      end

      def round(value, places)
        BigDecimal(value.to_s).round(places).to_s("F") unless value.nil?
      end
  end
end
