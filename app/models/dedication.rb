# frozen_string_literal: true

# "In honour of" / "in memory of" (D-02, D-06). Polymorphic: it hangs off a
# one-time Donation or off a RecurringPlan, which copies it onto each
# installment.
#
# `recipient_name` is meaningful only for a memory dedication — the form does
# not even render the field for `honor` (D-06) — so an honour dedication that
# carries one is invalid rather than silently storing a value nothing reads.
class Dedication < ApplicationRecord
  DEDICATION_TYPES = { honor: "honor", memory: "memory" }.freeze
  DEDICATABLE_TYPES = %w[Donation RecurringPlan].freeze

  belongs_to :dedicatable, polymorphic: true

  enum :dedication_type, DEDICATION_TYPES, validate: true

  normalizes :dedicatee_name, :recipient_name, :personal_message,
             with: ->(value) { value.strip.presence }
  normalizes :recipient_email, with: ->(value) { value.strip.downcase }

  validates :dedicatable_type, inclusion: { in: DEDICATABLE_TYPES }
  validates :dedicatee_name, presence: true
  validates :recipient_email, presence: true, format: { with: URI::MailTo::EMAIL_REGEXP }
  validates :recipient_name, absence: true, if: :honor?
end
