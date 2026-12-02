require "rails_helper"

# A failing page is reported to Sentry once, with where it failed and nothing about the account. The
# events are the ones Sentry would send, after the app's own setup (see spec/support/sentry.rb).
RSpec.describe "Error reporting", :sentry do
  let(:account) { create(:account) }

  def fail_dashboard(message = "something broke")
    allow_any_instance_of(Metrics::Dashboard).to receive(:call).and_raise(NoMethodError, message)
  end

  def load_page
    get account_path(account)
  rescue NoMethodError
    # The test environment lets an error out of the stack instead of showing the error page.
  end

  context "when a page fails with an unexpected error" do
    before do
      sign_in
      fail_dashboard
      load_page
    end

    it "reports it once, with the error type and where it happened" do
      event = sentry_events.sole
      exception = event.exception.values.last

      expect(exception.type).to eq("NoMethodError")
      expect(exception.stacktrace.frames.map(&:filename)).to include("app/controllers/accounts_controller.rb")
      expect(event.transaction).to eq("AccountsController#show")
      expect(event.tags).to eq(origin: "web")
    end

    it "tags the event with the environment" do
      expect(sentry_events.sole.environment).to eq(Rails.env)
    end

    it "reports the same failure again as the same error in the same place" do
      load_page

      first, second = sentry_events
      top = ->(event) { event.exception.values.last.then { |value| [ value.type, value.stacktrace.frames.last.then { |frame| [ frame.filename, frame.lineno ] } ] } }

      expect(sentry_events.size).to eq(2)
      expect(top.call(first)).to eq(top.call(second))
    end
  end

  # Everything below is invented. None of it may leave the app, whatever the request carried.
  describe "private data in a failing request" do
    let(:private_values) { [ "Falcon-7", "4,812.50", "4812.50", "owner@example.test", "session-cookie-value-123", "10.20.30.40", "correct-horse-battery" ] }

    def reported
      sentry_events.sole.to_json_compatible.to_json
    end

    it "sends none of what a signed-in page request carried" do
      sign_in create(:user, email_address: "owner@example.test")
      cookies[:last_account] = "session-cookie-value-123"
      fail_dashboard("Net profit was 4,812.50 for Falcon-7")

      begin
        get account_path(account, robot: "Falcon-7", balance: "4812.50"), headers: { "X-Forwarded-For" => "10.20.30.40" }
      rescue NoMethodError
        # Let out of the stack by the test environment.
      end

      expect(reported).not_to include(*private_values)
      expect(sentry_events.sole).to have_attributes(user: be_empty, message: be_blank)
    end

    it "sends none of what a form carried" do
      allow(User).to receive(:authenticate_by).and_raise(NoMethodError, "no user owner@example.test with 4,812.50")

      begin
        post session_path, params: { email_address: "owner@example.test", password: "correct-horse-battery", balance: "4812.50" }
      rescue NoMethodError
        # Let out of the stack by the test environment.
      end

      expect(reported).not_to include(*private_values)
      expect(sentry_events.sole.exception.values.last.type).to eq("NoMethodError")
    end
  end

  context "when the outcome is handled on purpose" do
    it "reports nothing for a record the user may not see" do
      sign_in create(:user, :demo)

      get account_path(account)

      expect(response).to have_http_status(:not_found)
      expect(sentry_events).to be_empty
    end

    it "reports nothing for a visitor who is not signed in" do
      get account_path(account)

      expect(response).to redirect_to(new_session_path)
      expect(sentry_events).to be_empty
    end
  end
end
