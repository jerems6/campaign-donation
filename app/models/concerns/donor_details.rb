# frozen_string_literal: true

# Everything the donor supplies about themselves on the form — step 2's contact
# details and receipt block (D-06), plus the privacy choice that governs how the
# card is rendered (D-07).
#
# Shared by Donation and RecurringPlan: a recurring commitment captures the same
# details once and every installment carries its own copy, so a donation row is
# renderable without loading its plan.
module DonorDetails
  extend ActiveSupport::Concern

  PRIVACIES = {
    public_donation: "public_donation", # name + amount
    name_only: "name_only",             # name, no amount
    amount_only: "amount_only"          # amount, no name
  }.freeze

  # Everything a recurring plan hands down to each of its installments (D-02).
  #
  # The list lives here, next to the fields themselves, so a donor field added
  # later cannot be silently left off the copy — a spec asserts an installment
  # matches its plan across exactly these attributes. The dedication is
  # deliberately **not** in it: one commitment is one dedication record, read
  # through the plan (D-02).
  COPIED_ATTRIBUTES = %w[
    donor_email
    donor_first_name
    donor_last_name
    donor_phone
    donor_receipt_name_differs
    donor_receipt_name
    donor_receipt_id_number
    donor_receipt_foreign_entity
    privacy
    comment
  ].freeze

  included do
    enum :privacy, PRIVACIES, validate: true

    normalizes :donor_email, with: ->(value) { value.strip.downcase }
    normalizes :donor_first_name, :donor_last_name, :donor_phone,
               :donor_receipt_name, :donor_receipt_id_number,
               with: ->(value) { value.strip.presence }
    normalizes :comment, with: ->(value) { value.strip.presence }

    validates :donor_email, presence: true, format: { with: URI::MailTo::EMAIL_REGEXP }
    validates :donor_first_name, :donor_last_name, :donor_phone, presence: true

    # The "different name on the receipt" checkbox reveals two required fields.
    validates :donor_receipt_name, :donor_receipt_id_number,
              presence: true, if: :donor_receipt_name_differs?
  end

  def donor_full_name
    "#{donor_first_name} #{donor_last_name}".strip
  end

  # The donor block as a plain hash, ready to be written onto another record.
  def donor_attributes
    attributes.slice(*COPIED_ATTRIBUTES)
  end

  # D-07: what the serializer is allowed to expose. Masking itself is Phase 4's.
  def show_donor_name?
    public_donation? || name_only?
  end

  def show_amount?
    public_donation? || amount_only?
  end
end
