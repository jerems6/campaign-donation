# frozen_string_literal: true

# One record per charge (D-02, D-03). `recurring_plan` is nil for a one-time
# donation; for a recurring one it points at the commitment and
# `installment_number` says which of the plan's monthly charges this row is.
#
# `fx_rate_to_ils` and `amount_ils_minor` are snapshots taken at creation, so a
# later rate change never restates a historical donation (D-04). They are filled
# in by `snapshot_exchange_rate` below and never touched again.
#
# A donation's whole life is three states and two one-way moves: it is created
# `pending`, the worker charges it, and it settles `paid` or `failed` (D-08).
# Both edges hang off that: the row is handed to ProcessDonationJob on creation,
# and reaching `paid` is what fires the D-09 dedication notification.
class Donation < ApplicationRecord
  include CurrencyEnum
  include DonorDetails

  # Refusing a transition is louder than quietly doing nothing, and this is money.
  class InvalidTransition < StandardError; end

  STATUSES = { pending: "pending", paid: "paid", failed: "failed" }.freeze

  # D-08: a charge is attempted once and settles once. `pending` is the only
  # status anything may move out of, so a job that somehow runs twice cannot
  # re-settle a donation — and, just as importantly, cannot fire the D-09
  # notification a second time.
  SETTLED_STATUSES = [ STATUSES[:paid], STATUSES[:failed] ].freeze

  belongs_to :campaign
  belongs_to :recurring_plan, optional: true
  # `validate: true` because `has_one` does not validate its target by default —
  # only `has_many` does. Without it a donation built with an invalid dedication
  # saves happily and drops the dedication on the floor, which is precisely the
  # combination that must not happen: the donor asked for a notification, the
  # charge goes through, and nothing was ever written to notify from (D-09).
  has_one :dedication, as: :dedicatable, dependent: :destroy, validate: true

  # Carried from the donate request to ProcessDonationJob, never persisted: the
  # `payment_outcome` param exactly as it arrived (D-08). It is not sanitised
  # here — PaymentOutcome.resolve is the single place that decides whether this
  # deployment honours it at all.
  attr_accessor :requested_payment_outcome

  # Generates the `pending` / `paid` / `failed` scopes and predicates; the
  # `paid` scope required by PHASES.md Phase 1 is the enum's own.
  enum :status, STATUSES, validate: true

  # Only paid donations reach the page, the progress bar or the donor count
  # (D-03, D-08). Newest first — this is the "Recent donations" feed.
  scope :publicly_visible, -> { paid.order(created_at: :desc, id: :desc) }

  # D-03: a recurring plan's installments all exist from day one, dated a month
  # apart. Only the ones that have come round may be charged.
  scope :due, ->(on = Date.current) { where(scheduled_on: ..on) }
  scope :chargeable, ->(on = Date.current) { pending.due(on) }

  # Runs before validation so the two snapshot columns are populated in time for
  # their own presence/numericality checks.
  before_validation :snapshot_exchange_rate, on: :create

  # D-08: every donation is created `pending` and handed to the worker. A row
  # that arrives already settled (a backfill, a fixture) has nothing to charge.
  after_create_commit :enqueue_payment_processing, if: :pending?

  # D-09: the trigger is the transition itself, so nothing has to be recorded on
  # the dedication to make this work. Creation does not notify; a failed charge
  # does not notify; a donation that never reaches `paid` never notifies.
  after_update_commit :enqueue_dedication_email, if: :just_became_paid?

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

  # D-03: has this installment's month come round yet?
  def due?(on = Date.current)
    scheduled_on.present? && scheduled_on <= on
  end

  def settled? = SETTLED_STATUSES.include?(status)

  # The two D-08 transitions, and the only two the app performs. `settle!` holds
  # the rule they share — out of `pending`, once — in one place, so a second
  # delivery of the payment job cannot charge a donation that has already
  # settled, whichever way it settled.
  def mark_paid! = settle!(STATUSES[:paid])
  def mark_failed! = settle!(STATUSES[:failed])

  def settle!(outcome)
    unless SETTLED_STATUSES.include?(outcome.to_s)
      raise InvalidTransition, "#{outcome.inspect} is not a settled status"
    end

    unless pending?
      raise InvalidTransition, "donation #{id} is already #{status}; only a pending donation settles"
    end

    update!(status: outcome)
  end

  # The dedication this donation notifies for (D-02, D-09). A one-time donation
  # carries its own; an installment reads its plan's, because a recurring
  # dedication lives on the commitment and is never copied onto the months.
  def owning_dedication
    dedication || recurring_plan&.dedication
  end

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

  def enqueue_payment_processing
    ProcessDonationJob.perform_later(id, payment_outcome: requested_payment_outcome)
  end

  # `saved_change_to_status` is `[from, to]`. Spelling the pair out rather than
  # asking `paid?` keeps this to the one transition D-09 names: a row created
  # `paid`, or re-saved while already `paid`, is not a donation "reaching" paid.
  def just_became_paid?
    saved_change_to_status == [ STATUSES[:pending], STATUSES[:paid] ]
  end

  def enqueue_dedication_email
    return if owning_dedication.nil?

    SendDedicationEmailJob.perform_later(id)
  end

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
