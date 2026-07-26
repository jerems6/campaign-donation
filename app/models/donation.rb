# frozen_string_literal: true

# One record per charge (D-02, D-03). `recurring_plan` is nil for a one-time
# donation; for a recurring one it points at the commitment and
# `installment_number` says which of the plan's monthly charges this row is.
#
# `fx_rate_to_ils` and `amount_ils_minor` are snapshots taken at creation, so a
# later rate change never restates a historical donation (D-04). Phase 2 fills
# them in; Phase 1 only requires them to be present and positive.
class Donation < ApplicationRecord
  include CurrencyEnum
  include DonorDetails

  STATUSES = { pending: "pending", paid: "paid", failed: "failed" }.freeze

  belongs_to :campaign
  belongs_to :recurring_plan, optional: true
  has_one :dedication, as: :dedicatable, dependent: :destroy

  # Generates the `pending` / `paid` / `failed` scopes and predicates; the
  # `paid` scope required by PHASES.md Phase 1 is the enum's own.
  enum :status, STATUSES, validate: true

  # Only paid donations reach the page, the progress bar or the donor count
  # (D-03, D-08). Newest first — this is the "Recent donations" feed.
  scope :publicly_visible, -> { paid.order(created_at: :desc, id: :desc) }

  validates :scheduled_on, presence: true
  validates :amount_minor, numericality: { only_integer: true, greater_than: 0 }
  validates :amount_ils_minor, numericality: { only_integer: true, greater_than: 0 }
  validates :fx_rate_to_ils, numericality: { greater_than: 0 }

  # An installment number is meaningful only inside a plan, and unique within it.
  validates :installment_number,
            numericality: { only_integer: true, greater_than: 0 },
            uniqueness: { scope: :recurring_plan_id },
            if: :recurring?
  validates :installment_number, absence: true, unless: :recurring?

  validate :installment_number_within_plan
  validate :recurring_plan_belongs_to_same_campaign

  def recurring? = recurring_plan_id.present?
  def one_time? = !recurring?

  private

  def installment_number_within_plan
    return unless recurring? && installment_number.present?
    return if recurring_plan.months.blank? || installment_number <= recurring_plan.months

    errors.add(:installment_number, :less_than_or_equal_to, count: recurring_plan.months)
  end

  def recurring_plan_belongs_to_same_campaign
    return unless recurring? && recurring_plan.present?
    return if recurring_plan.campaign_id == campaign_id

    errors.add(:recurring_plan, :invalid)
  end
end
