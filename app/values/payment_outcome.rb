# frozen_string_literal: true

# What the simulated gateway "returns" for a charge (D-08).
#
# There is no real payment processing in scope, so the outcome is decided here
# instead of by a provider: **every charge succeeds** unless a request asked for
# a failure *and* this deployment allows being asked.
#
# The gate is `config.x.allow_payment_outcome_override`, and it is checked in
# exactly one place — this method. That matters: it means a caller cannot get
# the rule wrong by forgetting to check the flag, and it means "the param is
# ignored entirely when the flag is off" is a property of one function rather
# than a convention spread across a controller and a worker. Anything upstream
# is free to pass the raw, untrusted param straight through.
module PaymentOutcome
  # The query param the donate request carries: `?payment_outcome=failed`.
  PARAM = :payment_outcome

  PAID = "paid"
  FAILED = "failed"

  # A charge succeeds unless something explicitly and legitimately says otherwise.
  DEFAULT = PAID

  OUTCOMES = [ PAID, FAILED ].freeze

  class << self
    # Anything at all can be handed in: nil, a stray string, a param from a URL
    # someone typed. Only a recognised outcome, on a deployment that permits the
    # override, is honoured; everything else settles to `paid`.
    def resolve(requested)
      return DEFAULT unless override_allowed?

      outcome = requested.to_s.strip.downcase
      OUTCOMES.include?(outcome) ? outcome : DEFAULT
    end

    def override_allowed?
      Rails.application.config.x.allow_payment_outcome_override.present?
    end
  end
end
