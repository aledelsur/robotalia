FactoryBot.define do
  factory :ai_call do
    feature { "analysis" }
    model { "claude-sonnet-5-5" }
    status { "ok" }
    input_tokens { 1_000 }
    output_tokens { 200 }
    cost_usd { 0.004 }
    latency_ms { 800 }

    trait :error do
      status { "error" }
      input_tokens { 0 }
      output_tokens { 0 }
      cost_usd { 0 }
      error_class { "Anthropic::Errors::InternalServerError" }
    end

    trait :capped do
      status { "capped" }
      input_tokens { 0 }
      output_tokens { 0 }
      cost_usd { 0 }
      latency_ms { nil }
    end
  end
end
