# frozen_string_literal: true

# Donor details are identical on Donation and RecurringPlan (both include
# DonorDetails), so both factories pull in these global traits.
FactoryBot.define do
  trait :donor_details do
    sequence(:donor_email) { |n| "donor#{n}@example.com" }
    donor_first_name { "Dana" }
    donor_last_name { "Levi" }
    donor_phone { "+972-52-555-0100" }
    privacy { :public_donation }
  end

  trait :name_only do
    privacy { :name_only }
  end

  trait :amount_only do
    privacy { :amount_only }
  end

  trait :with_comment do
    comment { "Planting this one for my grandmother." }
  end

  # D-06 step 2: "a different name and ID number on the receipt".
  trait :different_receipt_name do
    donor_receipt_name_differs { true }
    donor_receipt_name { "Levi Family Foundation" }
    donor_receipt_id_number { "514238866" }
  end
end
