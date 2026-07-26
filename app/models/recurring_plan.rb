# frozen_string_literal: true

# The donor's 2..36 month commitment (D-02, D-03). The plan is never charged:
# on submit, all N installments are created as `pending` Donation rows with
# monthly `scheduled_on` dates, and the worker processes only those already due.
# A 36-month plan therefore contributes one installment to the progress bar
# today, not its whole total.
#
# Phase 1 owns this structure only; Phase 3 owns the job that generates and
# processes the installments.
class RecurringPlan < ApplicationRecord
  include CurrencyEnum
  include DonorDetails

  MONTHS_RANGE = (2..36).freeze

  belongs_to :campaign
  has_many :donations, dependent: :destroy
  has_one :dedication, as: :dedicatable, dependent: :destroy

  validates :months, numericality: { only_integer: true, in: MONTHS_RANGE }
  validates :amount_minor, numericality: { only_integer: true, greater_than: 0 }

  # What the form shows as "Equals: ₪total" (D-06). Formatting is Phase 2's.
  def total_amount_minor
    return nil if amount_minor.nil? || months.nil?

    amount_minor * months
  end
end
