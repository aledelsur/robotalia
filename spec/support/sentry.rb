require "sentry/test_helper"

# Examples tagged `:sentry` see the app's real Sentry setup (config/initializers/sentry.rb), with a fake
# DSN, the test environment allowed, and the SDK's in-memory transport. `sentry_events` returns what
# would have been sent. Nothing leaves the machine, and an example that is not tagged sends nothing.
RSpec.configure do |config|
  config.include Sentry::TestHelper, :sentry

  config.before(:each, :sentry) { setup_sentry_test }
  config.after(:each, :sentry) { teardown_sentry_test }
end
