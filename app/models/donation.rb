# frozen_string_literal: true

# One record per charge (D-02, D-03). `recurring_plan` is nil for a one-time
# donation; for a recurring one it points at the commitment and
# `installment_number` says which of the plan's monthly charges this row is.
#
# `fx_rate_to_ils` and `amount_ils_minor` are snapshots taken at creation, so a
# later rate change never restates a historical donation (D-04). They are filled
# in by `snapshot_exchange_rate` below and never touched again.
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

  # Runs before validation so the two snapshot columns are populated in time for
  # their own presence/numericality checks.
  before_validation :snapshot_exchange_rate, on: :create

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

  # The amount as the donor gave it, in its own currency.
  def money
    return nil if amount_minor.nil? || currency.nil?

    Money.from_minor(amount_minor, currency)
  end

  # The ILS equivalent *as it was at creation* — read back off the snapshot
  # column, never recomputed from today's rate.
  def money_ils
    return nil if amount_ils_minor.nil?

    Money.from_minor(amount_ils_minor, CurrencyEnum::BASE_CURRENCY)
  end

  private

  # D-04: snapshot the rate and the ILS equivalent at creation, so a later rate
  # change never restates a historical donation.
  #
  # Only fills what the caller left blank. An explicitly supplied rate is
  # honoured as given — that is what lets a recurring installment inherit the
  # rate its plan was priced at, and what lets a backfill state a historical rate
  # outright.
  #
  # `amount_ils_minor` is derived from whichever rate ends up on the row, never
  # from a second lookup, so the two columns always agree and a historical
  # donation can be re-derived from itself years later. Both `||=` are lazy, so a
  # row that arrives with both set never touches the rate table.
  def snapshot_exchange_rate
    return if currency.blank? || amount_minor.blank?

    self.fx_rate_to_ils ||= ExchangeRateService.new.rate_to_ils(currency)
    self.amount_ils_minor ||= Money.round_to_integer(BigDecimal(amount_minor) * fx_rate_to_ils)
  rescue ExchangeRateService::MissingRateError => e
    # No rate on file means the app cannot honestly price this donation. Fail
    # the record rather than inventing par — a wrong number here is money.
    # Errors added here survive: `valid?` clears them *before* running the
    # before_validation callbacks, not after.
    errors.add(:currency, :no_exchange_rate)
    Rails.logger.warn("[Donation] #{e.message}; refusing to snapshot")
  end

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
