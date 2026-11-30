module AiUsageHelper
  # A single call costs a fraction of a cent, so two decimals would show 0.00.
  def usd_cost(amount)
    number_to_currency(amount, unit: "USD ", precision: 4)
  end

  def latency(milliseconds)
    milliseconds ? "#{number_with_delimiter(milliseconds)} ms" : DashboardHelper::DASH
  end
end
