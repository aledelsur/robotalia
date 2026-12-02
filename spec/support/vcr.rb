require "webmock/rspec"
require "vcr"

# Specs never reach the network: calls are stubbed with WebMock or replayed from cassettes.
WebMock.disable_net_connect!(allow_localhost: true)

VCR.configure do |config|
  config.cassette_library_dir = "spec/cassettes"
  config.hook_into :webmock
  config.configure_rspec_metadata!
  config.ignore_localhost = true
  # Cassettes are only replayed. To record the analyst's again, delete spec/cassettes/analyst and run
  # VCR_RECORD=1 bundle exec rspec spec/evals (see that spec). Each answer is recorded once, then replayed.
  config.default_cassette_options = { record: ENV["VCR_RECORD"].present? ? :new_episodes : :none }

  config.filter_sensitive_data("<ANTHROPIC_API_KEY>") { ENV["ANTHROPIC_API_KEY"] }
  %w[x-api-key authorization cookie].each do |header|
    config.before_record do |interaction|
      interaction.request.headers.delete_if { |name, _| name.casecmp?(header) }
    end
  end

  # Answers are saved in a public repo: keep what identifies the account or the request out.
  IDENTIFYING_RESPONSE_HEADERS = %w[anthropic-organization-id anthropic-workspace-id request-id x-request-id traceresponse cf-ray set-cookie
                                    anthropic-ratelimit-requests-limit anthropic-ratelimit-requests-remaining
                                    anthropic-ratelimit-requests-reset anthropic-ratelimit-tokens-limit
                                    anthropic-ratelimit-tokens-remaining anthropic-ratelimit-tokens-reset
                                    anthropic-ratelimit-input-tokens-limit anthropic-ratelimit-input-tokens-remaining
                                    anthropic-ratelimit-input-tokens-reset anthropic-ratelimit-output-tokens-limit
                                    anthropic-ratelimit-output-tokens-remaining anthropic-ratelimit-output-tokens-reset].freeze
  config.before_record do |interaction|
    interaction.response.headers.delete_if { |name, _| IDENTIFYING_RESPONSE_HEADERS.include?(name.downcase) }
  end
end
