# frozen_string_literal: true

FactoryBot.define do
  factory :exchange_rate do
    currency { :usd }
    rate_to_ils { 3.72 }
    fetched_at { Time.current }

    trait :base do
      currency { :ils }
      rate_to_ils { 1.0 }
    end
  end
end
