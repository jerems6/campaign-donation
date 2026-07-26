# frozen_string_literal: true

FactoryBot.define do
  factory :amount_tier do
    campaign
    amount_ils_minor { 18_000 } # ₪180
    label_en { "Plant a Tree of Life" }
    label_he { "נטיעת עץ חיים" }
    sequence(:position) { |n| n }
  end
end
