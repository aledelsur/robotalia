module Ai
  # What one call cost in USD, from its token counts and the prices in config/ai.yml.
  class Cost
    PER = 1_000_000

    def initialize(model:, input_tokens:, output_tokens:, cache_creation_input_tokens: 0, cache_read_input_tokens: 0)
      @model = model
      @tokens = {
        input: input_tokens,
        output: output_tokens,
        cache_write: cache_creation_input_tokens,
        cache_read: cache_read_input_tokens
      }
    end

    def call
      prices = prices_for_prompt_size
      total = @tokens.sum { |kind, count| count * BigDecimal(prices.fetch(kind).to_s) }

      (total / PER).round(6)
    end

    private
      def prices_for_prompt_size
        prices = Ai.config.fetch(:prices).fetch(@model.to_sym)
        long = prices[:long_prompt]
        long && prompt_tokens > long.fetch(:above_tokens) ? long : prices
      end

      def prompt_tokens
        @tokens.values_at(:input, :cache_write, :cache_read).sum
      end
  end
end
