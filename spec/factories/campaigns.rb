# frozen_string_literal: true

FactoryBot.define do
  factory :campaign do
    sequence(:slug) { |n| "orange-garden-#{n}" }
    goal_ils_minor { 500_000_000 } # ₪5,000,000
    accent_color { "#F5811F" }

    trait :with_contents do
      after(:create) do |campaign|
        create(:campaign_content, :english, campaign: campaign)
        create(:campaign_content, :hebrew, campaign: campaign)
      end
    end

    trait :with_amount_tiers do
      after(:create) do |campaign|
        [18_000, 26_000, 36_000, 180_000, 500_000].each_with_index do |amount, position|
          create(:amount_tier, campaign: campaign, amount_ils_minor: amount, position: position)
        end
      end
    end
  end
end
