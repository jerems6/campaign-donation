# frozen_string_literal: true

FactoryBot.define do
  factory :donation do
    donor_details

    campaign
    scheduled_on { Date.current }
    amount_minor { 18_000 } # ₪180
    currency { :ils }
    # Stated rather than snapshotted, so the bulk of the suite needs no
    # exchange_rates rows: these are the ILS identity values, and Donation
    # honours a snapshot the caller supplied (D-04). Leave both nil to exercise
    # the real snapshotting — spec/models/donation_snapshot_spec.rb does.
    fx_rate_to_ils { 1.0 }
    amount_ils_minor { 18_000 }
    status { :pending }

    trait :paid do
      status { :paid }
    end

    trait :failed do
      status { :failed }
    end

    # £50 at the seeded fallback rate, stated for the same reason as above.
    trait :in_gbp do
      currency { :gbp }
      amount_minor { 5_000 }
      fx_rate_to_ils { 4.71 }
      amount_ils_minor { 23_550 }
    end

    # A donation priced from the exchange_rates table at creation, the way the
    # Phase 6 form will submit one. The caller must have seeded a rate.
    trait :snapshotted do
      fx_rate_to_ils { nil }
      amount_ils_minor { nil }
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
