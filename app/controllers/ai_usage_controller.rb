# Open to every signed-in user, the demo login included: it shows totals, never content.
class AiUsageController < ApplicationController
  def show
    @report = Ai::UsageReport.new.call
  end
end
