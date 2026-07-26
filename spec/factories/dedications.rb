# frozen_string_literal: true

FactoryBot.define do
  factory :dedication do
    dedicatable { association :donation }
    dedication_type { :honor }
    dedicatee_name { "Sarah Levi" }
    recipient_email { "family@example.com" }
    personal_message { "Thinking of you on your birthday." }

    # recipient_name is only ever set for a memory dedication (D-06).
    trait :memory do
      dedication_type { :memory }
      recipient_name { "Yosef Levi" }
    end

    trait :for_recurring_plan do
      dedicatable { association :recurring_plan }
    end
  end
end
