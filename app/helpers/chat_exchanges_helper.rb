module ChatExchangesHelper
  TOOL_LABELS = {
    "metrics_for" => "Figures",
    "breakdown_by_symbol" => "Breakdown by symbol",
    "trades_between" => "Trades"
  }.freeze
  # The database keeps JSON keys in its own order, so they are shown in the order people read them.
  ARGUMENT_ORDER = %w[from to symbol robot limit].freeze

  # "Figures (from 2026-03-01, to 2026-03-31)": what Claude looked at, to check it on the dashboard.
  def tool_summary(tool_call)
    label = TOOL_LABELS.fetch(tool_call["name"], tool_call["name"].to_s.humanize)
    arguments = tool_call["input"].to_h.sort_by { |name, _| [ ARGUMENT_ORDER.index(name) || ARGUMENT_ORDER.size, name ] }
      .map { |name, value| "#{name.tr('_', ' ')} #{value}" }

    arguments.empty? ? "#{label} (all closed trades)" : "#{label} (#{arguments.join(', ')})"
  end
end
