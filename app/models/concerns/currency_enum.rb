# frozen_string_literal: true

# The four supported currencies, ILS being the base (DECISIONS.md D-04).
#
# Enum keys are lowercase so the generated predicates and scopes read like Ruby
# (`donation.gbp?`, `Donation.gbp`) while the stored value stays the ISO code.
# Phase 2 owns conversion; this concern only fixes the vocabulary.
module CurrencyEnum
  extend ActiveSupport::Concern

  CURRENCIES = { ils: "ILS", usd: "USD", cad: "CAD", gbp: "GBP" }.freeze
  BASE_CURRENCY = "ILS"

  included do
    enum :currency, CURRENCIES, validate: true
  end
end
