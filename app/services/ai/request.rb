module Ai
  # The only place that calls the Messages API. Every attempt leaves an AiCall behind:
  # sent, failed or refused by the daily cap.
  #
  #   Ai::Request.new(feature: "analysis", model_role: :analysis,
  #                   max_tokens: 1000, messages: [ ... ]).call
  class Request
    def initialize(feature:, model_role:, **params)
      @feature = feature
      @model = Ai.config.fetch(:models).fetch(model_role)
      @params = params
    end

    def call
      refuse if DailyCap.new.reached?

      client = Client.instance
      started = now

      begin
        message = client.messages.create(**@params, model: @model)
      rescue StandardError => error
        log("error", latency_ms: since(started), error_class: error.class.name)
        raise
      end

      log_success(message, since(started))
      message
    end

    private
      def refuse
        log("capped")
        raise CapReached
      end

      def log_success(message, latency_ms)
        tokens = {
          input_tokens: message.usage.input_tokens,
          output_tokens: message.usage.output_tokens,
          cache_creation_input_tokens: message.usage.cache_creation_input_tokens.to_i,
          cache_read_input_tokens: message.usage.cache_read_input_tokens.to_i
        }
        log("ok", latency_ms:, cost_usd: Cost.new(model: @model, **tokens).call, **tokens)
      end

      def log(status, **attributes)
        AiCall.create!(feature: @feature, model: @model, status:, **attributes)
      end

      def now
        Process.clock_gettime(Process::CLOCK_MONOTONIC)
      end

      def since(started)
        ((now - started) * 1000).round
      end
  end
end
