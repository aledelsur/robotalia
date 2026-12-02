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
