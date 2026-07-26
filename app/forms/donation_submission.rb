# frozen_string_literal: true

# What the donation form's step 2 submits (D-06), turned into rows.
#
# It exists because one submit can write up to three kinds of record — a
# `RecurringPlan`, its N `Donation` installments and a `Dedication` — and
# because the names on the wire are not the names in the database. The form
# speaks jgive's field names (`purposeAmount`, `dedication.hasDedication`,
# `dedication.name`), which D-06 keeps for fidelity; the models speak
# `amount_minor`, `dedicatee_name`. Something has to translate, in both
# directions: the parameters on the way in and the validation errors on the way
# back out, because an error keyed `donor_email` would land on no field the form
# renders.
#
# Three rules this object exists to keep:
#
# **Everything is one transaction.** Not for tidiness — for ordering. A
# `Donation`'s `after_create_commit` hands it to `ProcessDonationJob`, and that
# job can settle it to `paid` immediately, which is the trigger for D-09's
# dedication notification. If the dedication were written after the donation's
# transaction committed, a fast worker could reach `paid` while the dedication
# did not yet exist and the notification would silently not fire. Inside one
# transaction the commit callbacks run after everything is on disk, so the
# dedication is always there before the charge is.
#
# **A recurring donation goes through `RecurringPlan.create_with_installments!`
# and nothing else.** D-04's amendment — one FX lookup at plan creation, written
# onto every installment — lives inside that method. Building installments here
# would compile today (they would even hold the same numbers today, because all
# N rows are written in the same instant) and would quietly become wrong the day
# generation moves.
#
# **The currency is the URL's, never the form's.** D-04 and D-05 make the
# currency a path segment; changing it is a navigation, which Phase 5 built. The
# `currency` field D-06 lists is carried so the payload matches jgive's shape and
# so the client can render its own labels, but the value this class charges in is
# the one the controller resolved from `/:locale/:currency/`. A form field cannot
# be used to charge in a currency the page was not priced in.
class DonationSubmission
  # Client field name for anything that has no better home — a model error on an
  # attribute the form does not render, which should not happen and must not be
  # swallowed if it does.
  BASE_KEY = "base"

  # Model attribute => the name the form renders it under (D-06).
  DONOR_KEYS = {
    "amount_minor" => "purposeAmount",
    "currency" => "currency",
    "months" => "months",
    "privacy" => "privacy",
    "comment" => "comment",
    "donor_email" => "donor.email",
    "donor_first_name" => "donor.firstName",
    "donor_last_name" => "donor.lastName",
    "donor_phone" => "donor.phone",
    "donor_receipt_name" => "receipt.name",
    "donor_receipt_id_number" => "receipt.idNumber",
    "donor_receipt_foreign_entity" => "receipt.foreignEntity"
  }.freeze

  DEDICATION_KEYS = {
    "dedication_type" => "dedication.dedicationType",
    "dedicatee_name" => "dedication.name",
    "recipient_name" => "dedication.recipientName",
    "recipient_email" => "dedication.email",
    "personal_message" => "dedication.personalMessage"
  }.freeze

  DEDICATION_TYPES = Dedication::DEDICATION_TYPES.values.freeze
  PRIVACIES = DonorDetails::PRIVACIES.values.freeze

  attr_reader :campaign, :currency, :params, :payment_outcome, :errors,
              :donation, :recurring_plan

  def initialize(campaign:, currency:, params:, payment_outcome: nil)
    @campaign = campaign
    @currency = currency
    @params = params.to_h.with_indifferent_access
    @payment_outcome = payment_outcome
    @errors = {}
  end

  # true when the rows are on disk. false leaves `errors` keyed by the names the
  # form renders, ready to go back as Inertia's errors prop.
  def save
    validate_amount
    validate_months
    validate_privacy
    return false if errors.any?

    # `requires_new` so this is a savepoint of its own rather than joining an
    # enclosing transaction. Without it, a raise here unwinds to the caller
    # without undoing anything an outer transaction had already written — which
    # is invisible in production, where nothing wraps a request, and very
    # visible under `use_transactional_fixtures`, where every spec runs inside
    # one. Making the rollback structural rather than incidental is what lets a
    # spec assert "nothing was written" and mean it.
    ActiveRecord::Base.transaction(requires_new: true) do
      recurring? ? create_recurring! : create_one_time!
    end

    errors.empty?
  rescue ActiveRecord::RecordInvalid => e
    absorb(e.record)
    false
  end

  # The donation whose progress the donor should be told about: the one-time row,
  # or a recurring plan's first installment — the only one of its N months that
  # is due today (D-03).
  def charged_donation
    donation || recurring_plan&.donations&.order(:installment_number)&.first
  end

  def recurring? = boolean(params[:recurring])

  def dedicated? = boolean(params.dig(:dedication, :hasDedication))

  private

  # ---- input-level validation -------------------------------------------
  #
  # Three things are checked before anything is built, because all three would
  # otherwise blow up rather than fail: an unparseable amount has no integer to
  # write, a months value outside 2..36 would be caught by the model but only
  # after the plan had been half-built, and a privacy value outside the enum
  # raises ArgumentError on assignment rather than adding an error.

  def validate_amount
    result = parsed_amount
    return if result.valid?

    errors[DONOR_KEYS.fetch("amount_minor")] =
      I18n.t("donations.errors.amount.#{result.reason}")
  end

  def validate_months
    return unless recurring?

    months = params[:months]
    return if months.to_s.match?(/\A\d+\z/) && RecurringPlan::MONTHS_RANGE.cover?(months.to_i)

    errors[DONOR_KEYS.fetch("months")] = I18n.t(
      "donations.errors.months.out_of_range",
      min: RecurringPlan::MONTHS_RANGE.min,
      max: RecurringPlan::MONTHS_RANGE.max
    )
  end

  # D-07: exactly three options, and no anonymous mode. A value outside them is
  # not a donor's choice, it is a hand-written request.
  def validate_privacy
    return if PRIVACIES.include?(privacy)

    errors[DONOR_KEYS.fetch("privacy")] = I18n.t("donations.errors.privacy.invalid")
  end

  def parsed_amount
    @parsed_amount ||= AmountInput.parse(params[:purposeAmount], currency)
  end

  # ---- writing -----------------------------------------------------------

  def create_one_time!
    @donation = campaign.donations.new(
      donor_attributes.merge(
        scheduled_on: Date.current,
        amount_minor: parsed_amount.amount_minor,
        currency: currency,
        status: :pending,
        requested_payment_outcome: payment_outcome
      )
    )

    # Built rather than created, so the dedication is validated and saved as part
    # of the donation's own save and a bad dedication does not leave an orphan
    # donation behind.
    donation.build_dedication(dedication_attributes) if dedicated?
    donation.save!
  end

  def create_recurring!
    @recurring_plan = RecurringPlan.create_with_installments!(
      donor_attributes.merge(
        campaign: campaign,
        months: params[:months].to_i,
        amount_minor: parsed_amount.amount_minor,
        currency: currency,
        requested_payment_outcome: payment_outcome
      )
    )

    # On the plan, never on the installments (D-02): one commitment is one
    # dedication record, and a paid month reads it through
    # `donation.recurring_plan.dedication`.
    recurring_plan.create_dedication!(dedication_attributes) if dedicated?
  end

  def donor_attributes
    receipt = params.fetch(:receipt, {})
    donor = params.fetch(:donor, {})

    {
      donor_email: donor[:email].to_s,
      donor_first_name: donor[:firstName].to_s,
      donor_last_name: donor[:lastName].to_s,
      donor_phone: donor[:phone].to_s,
      donor_receipt_name_differs: boolean(receipt[:differs]),
      donor_receipt_name: boolean(receipt[:differs]) ? receipt[:name].to_s : nil,
      donor_receipt_id_number: boolean(receipt[:differs]) ? receipt[:idNumber].to_s : nil,
      donor_receipt_foreign_entity: boolean(receipt[:differs]) && boolean(receipt[:foreignEntity]),
      privacy: privacy,
      comment: params[:comment].to_s
    }
  end

  # `recipientName` is only rendered for a memory dedication (D-06) and is
  # invalid on an honour one (D-02), so a value left behind in the client's state
  # by a donor who switched type is dropped rather than submitted.
  def dedication_attributes
    dedication = params.fetch(:dedication, {})
    type = dedication[:dedicationType].to_s

    {
      dedication_type: DEDICATION_TYPES.include?(type) ? type : nil,
      dedicatee_name: dedication[:name].to_s,
      recipient_name: (dedication[:recipientName].to_s if type == Dedication::DEDICATION_TYPES[:memory]),
      recipient_email: dedication[:email].to_s,
      personal_message: dedication[:personalMessage].to_s
    }
  end

  # Read once: `privacy` is checked before the write and assigned during it, and
  # an enum assignment of an unknown value raises rather than invalidates.
  def privacy
    @privacy ||= params[:privacy].to_s
  end

  # ---- errors ------------------------------------------------------------

  # An invalid record's errors, renamed to the fields the form actually renders.
  #
  # A Donation with an invalid `has_one :dedication` reports its child's errors
  # prefixed — `dedication.dedicatee_name` — because autosave validates the
  # association; a RecurringPlan's dedication is written separately and arrives
  # as a Dedication in its own right. Both end up under the same client keys.
  def absorb(record)
    record.errors.each do |error|
      # `validate: true` on the `has_one` reports the whole association as
      # `dedication: is invalid` — true, and useless to a form with five
      # dedication fields on it. The child's own errors say which one, and they
      # are populated because validating the association is what ran them.
      next if error.attribute == :dedication

      key = client_key(record, error.attribute.to_s)
      errors[key] ||= message_for(key, error)
    end

    dedication = record.try(:dedication)
    absorb(dedication) if dedication&.errors&.any?
  end

  # The label comes from `donations.fields.*` keyed by the **client** name, not
  # from the model's human attribute name: an error on `dedicatee_name` is shown
  # under a field the form calls "Dedicatee's Name", and Rails' own full message
  # would say "Dedicatee name" — or, for a nested one, "Dedication dedicatee
  # name". The message half is the model's, untouched.
  def message_for(key, error)
    return error.full_message if key == BASE_KEY

    "#{I18n.t("donations.fields.#{key}", default: key.humanize)} #{error.message}"
  end

  def client_key(record, attribute)
    if attribute.start_with?("dedication.")
      DEDICATION_KEYS.fetch(attribute.delete_prefix("dedication."), BASE_KEY)
    elsif record.is_a?(Dedication)
      DEDICATION_KEYS.fetch(attribute, BASE_KEY)
    else
      DONOR_KEYS.fetch(attribute, BASE_KEY)
    end
  end

  # JSON sends real booleans, but a form-encoded fallback sends "1"/"0"/"true",
  # and a missing key sends nothing at all.
  def boolean(value)
    ActiveModel::Type::Boolean.new.cast(value).present?
  end
end
