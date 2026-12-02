FactoryBot.define do
  factory :performance_analysis do
    account
    status { "queued" }
    input { { "currency" => "USD", "summary" => { "trades" => 3 } } }
    sequence(:input_digest) { |n| Digest::SHA256.hexdigest("input-#{n}") }
    filter_params { {} }

    trait :completed do
      status { "completed" }
      model { "claude-sonnet-5-5" }
      result do
        {
          "summary" => "The account made a small profit over three trades.",
          "strengths" => [ "Net profit is positive." ],
          "risks" => [ "Only three trades." ],
          "unusual_patterns" => [ "One trade made most of the profit." ],
          "suggestions" => [ "Look at how the biggest trade was entered." ]
        }
      end
    end

    trait :failed do
      status { "failed" }
      error_message { "The daily limit of Claude calls has been reached. Try again tomorrow." }
    end
  end
end
