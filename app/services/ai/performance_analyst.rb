module Ai
  # Asks Claude to read the figures of one view of an account (see Ai::PerformanceInput)
  # and returns its answer as a checked hash: a summary and four lists. Nothing else is
  # ever saved, so the app never parses free text.
  class PerformanceAnalyst
    # Safe to show to the user.
    class InvalidAnalysis < StandardError; end

    LISTS = %w[strengths risks unusual_patterns suggestions].freeze
    MAX_ITEMS = 5
    MAX_SUMMARY = 1_200
    MAX_ITEM = 400

    SCHEMA = {
      type: "object",
      properties: {
        "summary" => { type: "string" },
        **LISTS.to_h { [ _1, { type: "array", items: { type: "string" } } ] }
      },
      required: [ "summary", *LISTS ],
      additionalProperties: false
    }.freeze

    INSTRUCTIONS = <<~TEXT
      You are the performance analyst inside Robotalia, an app that tracks trading accounts run by trading robots. You receive a JSON document with figures that Robotalia calculated for one view of an account: the whole account, or one date range, symbol or robot (see "view"). Write a short analysis for the account's owner.

      Rules:
      - Use only numbers that appear in the JSON, written exactly as they appear. Never calculate, estimate or round a number yourself.
      - Do not count or compare things into new numbers. Do not write "four of six months", "four months were positive", "twice as large", "a third of the profit" or a total, difference or ratio that is not in the JSON. Never say how many months, symbols or robots have some quality; name them instead. To compare, name both figures as they appear, or use words such as "larger" and "smaller".
      - Write in plain words, never in field names. Say "return", not "return_percent"; say "maximum drawdown", not "max_drawdown_percent". Write percentages with the % sign.
      - A null figure is not defined, such as a profit factor when there are no losing trades. Say it is not defined; do not guess it.
      - Money amounts are in the currency given. Percentages are written without the % sign in the JSON.
      - Describe what the figures show and point out what deserves a look. Do not predict results and do not tell the owner to buy, sell, or change position sizes. This is analysis, not financial advice.
      - Use plain English and short sentences. Name symbols and robots as they appear in the JSON.
      - Fields: "summary" is 2 to 4 sentences. "strengths", "risks", "unusual_patterns" and "suggestions" each hold 1 to 4 items of one sentence. Suggestions are things for the owner to check or review. If nothing is unusual, say so in one item.
    TEXT

    def initialize(payload)
      @payload = payload
    end

    def call
      message = Request.new(
        feature: "performance_analysis", model_role: :analysis, max_tokens: 8_000,
        system_: INSTRUCTIONS,
        output_config: { effort: :medium, format: { type: :json_schema, schema: SCHEMA } },
        messages: [ { role: "user", content: JSON.generate(@payload) } ]
      ).call

      { result: checked(message), model: message.model.to_s }
    end

    private
      def checked(message)
        raise InvalidAnalysis, "Claude declined to analyze this view." if message.stop_reason == :refusal
        raise InvalidAnalysis, "The analysis was cut off before it was finished. Try again." if message.stop_reason == :max_tokens

        text = message.content.find { _1.type == :text }&.text
        result = JSON.parse(text.to_s)
        raise InvalidAnalysis, "Claude's answer was not in the expected form." unless valid?(result)

        result
      rescue JSON::ParserError
        raise InvalidAnalysis, "Claude's answer could not be read."
      end

      def valid?(result)
        result.is_a?(Hash) && result.keys.sort == [ "summary", *LISTS ].sort &&
          text?(result["summary"], MAX_SUMMARY) && LISTS.all? { items?(result[_1]) }
      end

      def items?(list)
        list.is_a?(Array) && list.size.between?(1, MAX_ITEMS) && list.all? { text?(_1, MAX_ITEM) }
      end

      def text?(value, limit)
        value.is_a?(String) && value.strip.present? && value.size <= limit
      end
  end
end
