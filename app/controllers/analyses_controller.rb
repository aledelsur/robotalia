# Starts an analysis of the figures the dashboard shows for the current filters.
class AnalysesController < ApplicationController
  def create
    account = Account.visible_to(Current.user).find(params[:account_id])
    filter = Metrics::Filter.from_params(account, params)
    dashboard = Metrics::Dashboard.new(filter).call

    if dashboard.summary.trades.zero?
      redirect_to account_path(account, filter.to_params), alert: "No closed trades match these filters.", status: :see_other
    else
      analysis = PerformanceAnalysis.request(account, Ai::PerformanceInput.new(filter, dashboard).call)
      # Only a new analysis starts a job. One already running or finished is shown as it is.
      PerformanceAnalysisJob.perform_later(analysis) if analysis.previously_new_record?
      redirect_to account_path(account, filter.to_params), status: :see_other
    end
  end
end
