require "rails_helper"

RSpec.describe "Claude usage" do
  it "asks visitors to sign in" do
    get ai_usage_path

    expect(response).to redirect_to(new_session_path)
  end

  it "shows an empty state before the first call" do
    sign_in
    get ai_usage_path

    expect(response.body).to include("No Claude calls yet.", "0 of 50")
  end

  it "shows the demo user the totals per feature" do
    create(:ai_call, cost_usd: 0.000352)
    create(:ai_call, :capped, feature: "chat")
    sign_in create(:user, :demo)
    get ai_usage_path

    expect(response.body).to include("1 of 50", "analysis", "chat", "USD 0.0004", "800 ms", DashboardHelper::DASH)
    expect(response.body).not_to include("No Claude calls yet.")
  end

  it "is linked from the navigation" do
    sign_in
    get root_path

    expect(response.body).to include(%(href="#{ai_usage_path}"))
  end
end
