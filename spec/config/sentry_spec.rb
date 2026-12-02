require "rails_helper"

# The app's Sentry setup in config/initializers/sentry.rb, seen through the events it would send.
RSpec.describe "Sentry setup", :sentry do
  describe "outcomes the app handles on purpose" do
    [ Ai::CapReached, Mt5Report::Parser::InvalidReport, ActiveRecord::RecordNotFound ].each do |error_class|
      it "does not report #{error_class}" do
        Sentry.capture_exception(error_class.new)

        expect(sentry_events).to be_empty
      end
    end

    it "does report an error nobody expected" do
      Sentry.capture_exception(RuntimeError.new("unexpected"))

      expect(sentry_events.size).to eq(1)
    end
  end
end
