# frozen_string_literal: true

FactoryBot.define do
  factory :donation do
    donor_details

    campaign
    scheduled_on { Date.current }
    amount_minor { 18_000 } # ₪180
    currency { :ils }
    # Phase 2 owns the real snapshotting; these are the ILS identity values.
    fx_rate_to_ils { 1.0 }
    amount_ils_minor { 18_000 }
    status { :pending }

    trait :paid do
      status { :paid }
    end

    trait :failed do
      status { :failed }
    end

    trait :in_gbp do
      currency { :gbp }
      amount_minor { 5_000 } # £50
      fx_rate_to_ils { 4.71 }
      amount_ils_minor { 23_550 }
    end

    # An installment of a recurring plan (D-03). The plan is created on the same
    # campaign, which the model requires.
    trait :recurring do
      recurring_plan { association :recurring_plan, campaign: campaign }
      installment_number { 1 }
    end

    trait :with_dedication do
      after(:create) { |donation| create(:dedication, dedicatable: donation) }
    end
  end
end
