# frozen_string_literal: true

# One row per supported currency (D-04). Seeded with fallback rates so the app
# works with no network; Phase 2's FetchExchangeRatesJob refreshes them in place
# and Phase 2 owns lookup and conversion.
class ExchangeRate < ApplicationRecord
  include CurrencyEnum

  validates :currency, uniqueness: true
  validates :rate_to_ils, numericality: { greater_than: 0 }
  validates :fetched_at, presence: true
end
