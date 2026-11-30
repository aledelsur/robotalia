module Ai
  # The one Anthropic client of the app. It is thread-safe, so it is built once, and only
  # when first used: the app boots and the specs run without an API key.
  module Client
    class MissingApiKey < StandardError; end

    LOCK = Mutex.new

    class << self
      def instance
        LOCK.synchronize { @instance ||= ::Anthropic::Client.new(api_key: api_key) }
      end

      def reset!
        LOCK.synchronize { @instance = nil }
      end

      # ENV comes first, so a development key wins over the one in credentials.
      # Production sets no ENV key and reads credentials.
      def api_key
        ENV["ANTHROPIC_API_KEY"].presence ||
          Rails.application.credentials.dig(:anthropic, :api_key).presence ||
          raise(MissingApiKey, "Set ANTHROPIC_API_KEY, or anthropic.api_key in Rails credentials")
      end
    end
  end
end
