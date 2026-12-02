FactoryBot.define do
  factory :chat_exchange do
    account
    session { association :session }
    question { "How did the account do in March?" }
    status { "queued" }

    trait :completed do
      status { "completed" }
      answer { "Net profit in March was 120.5 USD over 4 trades." }
      model { "claude-sonnet-5-5" }
      tool_calls { [ { "name" => "metrics_for", "input" => { "from" => "2026-03-01", "to" => "2026-03-31" } } ] }
    end

    trait :failed do
      status { "failed" }
      error_message { "The daily limit of Claude calls has been reached. Try again tomorrow." }
    end
  end
end
