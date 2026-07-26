# frozen_string_literal: true

FactoryBot.define do
  factory :recurring_plan do
    donor_details

    campaign
    months { 12 }
    amount_minor { 18_000 } # ₪180 a month
    currency { :ils }

    trait :shortest do
      months { 2 }
    end

    trait :longest do
      months { 36 }
    end

    trait :with_dedication do
      after(:create) { |plan| create(:dedication, dedicatable: plan) }
    end

    # The plan as a donor's submit really leaves it (D-03): all N months on
    # file, every one of them pending. The bare factory stays cheap on purpose —
    # most specs want a plan, not 12 extra rows.
    trait :with_installments do
      after(:create, &:generate_installments!)
    end
  end
end
