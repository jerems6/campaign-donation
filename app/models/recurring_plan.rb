# frozen_string_literal: true

# The donor's 2..36 month commitment (D-02, D-03). The plan is never charged:
# on submit, all N installments are created as `pending` Donation rows with
# monthly `scheduled_on` dates, and the worker processes only those already due.
# A 36-month plan therefore contributes one installment to the progress bar
# today, not its whole total.
#
class RecurringPlan < ApplicationRecord
  include CurrencyEnum
  include DonorDetails

  MONTHS_RANGE = (2..36).freeze

  belongs_to :campaign
  has_many :donations, dependent: :destroy
  # `validate: true` because `has_one` does not validate its target by default —
  # only `has_many` does. Without it a donation built with an invalid dedication
  # saves happily and drops the dedication on the floor, which is precisely the
  # combination that must not happen: the donor asked for a notification, the
  # charge goes through, and nothing was ever written to notify from (D-09).
  has_one :dedication, as: :dedicatable, dependent: :destroy, validate: true

  validates :months, numericality: { only_integer: true, in: MONTHS_RANGE }
  validates :amount_minor, numericality: { only_integer: true, greater_than: 0 }

  # Carried through to every installment, and from there to the worker (D-08).
  attr_accessor :requested_payment_outcome

  # The one call that creates a recurring donation: the plan and all N of its
  # installments, in a single transaction, so a plan can never exist without its
  # months (D-03). Phase 6's controller calls this, not `create!`.
  #
  # Generation is deliberately *not* an `after_create` callback. A plan is a
  # useful thing to build in isolation — the specs and factories do it
  # constantly — and a callback that quietly writes 36 rows every time one is
  # constructed makes that impossible.
  def self.create_with_installments!(attributes = {})
    transaction do
      plan = create!(attributes)
      plan.generate_installments!
      plan
    end
  end

  # D-03: all N monthly charges up front, every one of them `pending`, dated a
  # month apart from today. No scheduler is involved — the worker charges only
  # what is due, so installment #1 settles today and #2 waits for next month.
  #
  # Idempotent: a plan that already has installments is left alone, so a retried
  # create cannot double a donor's commitment.
  def generate_installments!
    return donations.order(:installment_number).to_a if donations.exists?

    # Priced once, from today's rate, and that one rate is written onto every
    # month. The alternative — letting each installment snapshot its own rate at
    # creation — would be the same number today and a different one the moment
    # generation is ever moved; this way the plan's price is a single fact.
    rate = ExchangeRateService.new.rate_to_ils(currency)
    first_due_on = Date.current

    Array.new(months) do |index|
      donations.create!(installment_attributes(index, rate, first_due_on))
    end
  end

  # What the form shows as "Equals: ₪total" (D-06). Formatting is Phase 2's.
  def total_amount_minor
    return nil if amount_minor.nil? || months.nil?

    amount_minor * months
  end

  private

  def installment_attributes(index, rate, first_due_on)
    donor_attributes.merge(
      campaign_id: campaign_id,
      installment_number: index + 1,
      # `advance` off the original date, not off the previous installment, so a
      # plan started on the 31st lands on the 28th in February and back on the
      # 31st in March rather than drifting earlier every month.
      scheduled_on: first_due_on.advance(months: index),
      amount_minor: amount_minor,
      currency: currency,
      # Supplying the rate means Donation's snapshot callback derives
      # `amount_ils_minor` from it and never touches the rate table (D-04).
      fx_rate_to_ils: rate,
      status: :pending,
      requested_payment_outcome: requested_payment_outcome
    )
  end
end
