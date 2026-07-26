# frozen_string_literal: true

# A preset amount button on step 1 of the form (D-02, D-06). Amounts are ILS;
# the donor's chosen currency is applied on top of them in Phase 2.
class AmountTier < ApplicationRecord
  belongs_to :campaign

  scope :ordered, -> { order(:position) }

  validates :amount_ils_minor, numericality: { only_integer: true, greater_than: 0 }
  validates :label_en, :label_he, presence: true
  validates :position,
            numericality: { only_integer: true, greater_than_or_equal_to: 0 },
            uniqueness: { scope: :campaign_id }

  def label_for(locale)
    locale.to_s == "he" ? label_he : label_en
  end
end
