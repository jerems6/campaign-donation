# frozen_string_literal: true

# ExchangeRate — one row per supported currency, ILS is the base (D-04).
# Seeded with fallback rates so the app works with no network; Phase 2's
# FetchExchangeRatesJob refreshes them in place.
class CreateExchangeRates < ActiveRecord::Migration[8.1]
  def change
    create_table :exchange_rates do |t|
      t.string :currency, null: false
      t.decimal :rate_to_ils, precision: 18, scale: 8, null: false
      t.datetime :fetched_at, null: false

      t.timestamps
    end

    add_index :exchange_rates, :currency, unique: true
  end
end
