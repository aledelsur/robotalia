module Ai
  # The three read-only tools Claude can use in "Ask Robotalia". Each one is built with a single
  # account, so Claude can only ever see that account: it never names an account itself.
  #
  # Results are JSON text in the same rounded form as Ai::PerformanceInput, so they hold figures
  # Robotalia calculated and nothing that identifies the account. Trades carry only the closing
  # time, symbol, side, volume, net profit and robot name: no ticket, comment, prices, stop loss
  # or take profit.
  class ChatTools
    # The message is written for Claude, which can read it and try again.
    class Error < StandardError; end

    MAX_TRADES = 50
    DEFAULT_TRADES = 25
    # The database keeps JSON keys in its own order, so saved arguments are shown in this one.
    ARGUMENT_ORDER = %w[from to symbol robot limit].freeze

    # Arguments in the order people read them.
    def self.ordered(input)
      input.to_h.sort_by { |name, _| [ ARGUMENT_ORDER.index(name) || ARGUMENT_ORDER.size, name ] }
    end

    DATE = { type: "string", description: "A date as YYYY-MM-DD, the last day included" }.freeze
    RANGE = {
      from: { type: "string", description: "First day to include, as YYYY-MM-DD. Leave out for no start limit." },
      to: { type: "string", description: "Last day to include, as YYYY-MM-DD. Leave out for no end limit." }
    }.freeze

    DEFINITIONS = [
      {
        name: "metrics_for",
        description: "The account's headline figures for a slice of its closed trades: net profit, return, win rate, profit factor, " \
                     "expectancy, average and largest win and loss, longest losing streak, maximum drawdown, and net profit by month. " \
                     "Use it for questions about how the account, a symbol or a robot performed over a period.",
        input_schema: {
          type: "object",
          properties: RANGE.merge(
            symbol: { type: "string", description: "Only this symbol, such as EURUSD" },
            robot: { type: "string", description: "Only this robot, by its exact name" }
          ),
          required: []
        }
      },
      {
        name: "breakdown_by_symbol",
        description: "One row for each symbol traded, best first: trades, wins, losses, net profit, win rate and profit factor. " \
                     "Use it to compare symbols or find the best and worst one.",
        input_schema: { type: "object", properties: RANGE, required: [] }
      },
      {
        name: "trades_between",
        description: "The individual closed trades between two dates, newest first, with their closing time, symbol, side, volume, " \
                     "net profit and robot. At most #{MAX_TRADES} are returned, with the total that matched. " \
                     "Use it to look at particular trades, such as the biggest loss in a week.",
        input_schema: {
          type: "object",
          properties: {
            from: DATE,
            to: DATE,
            symbol: { type: "string", description: "Only this symbol, such as EURUSD" },
            limit: { type: "integer", description: "How many trades to return, #{DEFAULT_TRADES} if left out, #{MAX_TRADES} at most" }
          },
          required: %w[from to]
        }
      }
    ].freeze

    NAMES = DEFINITIONS.map { _1.fetch(:name) }.freeze

    def initialize(account)
      @account = account
    end

    # Runs a tool for Claude and returns its result as JSON text. Raises Error with a message
    # for Claude when the request cannot be answered.
    def call(name, input = {})
      raise Error, "There is no tool named #{name}. The tools are #{NAMES.join(', ')}." unless NAMES.include?(name.to_s)

      JSON.generate(public_send(name, (input || {}).to_h.transform_keys(&:to_s)))
    end

    def metrics_for(input)
      filter = filter_from(input, symbol: true, robot: true)
      return empty if filter.trades.none?

      figures(filter).slice("currency", "view", "summary", "months", "months_omitted")
    end

    def breakdown_by_symbol(input)
      filter = filter_from(input)
      return empty if filter.trades.none?

      figures(filter).slice("currency", "view", "symbols", "symbols_omitted")
    end

    def trades_between(input)
      raise Error, "trades_between needs both from and to, as YYYY-MM-DD." if input["from"].blank? || input["to"].blank?

      filter = filter_from(input, symbol: true)
      trades = filter.trades.includes(:robot).order(closed_at: :desc, position_id: :desc)

      {
        "currency" => @account.currency,
        "total_matching" => trades.count,
        "trades" => trades.limit(limit_from(input)).map { trade(_1) }
      }
    end

    private
      def figures(filter)
        Ai::PerformanceInput.new(filter, Metrics::Dashboard.new(filter).call).call.payload
      end

      def empty
        { "currency" => @account.currency, "trades" => 0, "note" => "No closed trades match this slice." }
      end

      def filter_from(input, symbol: false, robot: false)
        Metrics::Filter.new(
          account: @account, from: date(input, "from"), to: date(input, "to"),
          symbol: (input["symbol"].presence if symbol), robot_id: (robot_id(input["robot"]) if robot)
        )
      end

      def date(input, key)
        return if input[key].blank?

        Date.iso8601(input[key].to_s)
      rescue Date::Error
        raise Error, "#{key} must be a date written as YYYY-MM-DD, such as 2026-03-31."
      end

      def robot_id(name)
        return if name.blank?

        @account.robots.find_by(name: name.to_s)&.id ||
          raise(Error, "There is no robot named #{name}. The robots are #{@account.robots.order(:name).pluck(:name).join(', ')}.")
      end

      def limit_from(input)
        requested = Integer(input["limit"].to_s, 10, exception: false) || DEFAULT_TRADES
        requested.clamp(1, MAX_TRADES)
      end

      def trade(trade)
        {
          "closed_at" => trade.closed_at.utc.iso8601, "symbol" => trade.symbol, "side" => trade.side,
          "volume" => trade.volume.to_s("F"), "net_profit" => trade.net_profit.round(2).to_s("F"), "robot" => trade.robot&.name
        }
      end
  end
end
