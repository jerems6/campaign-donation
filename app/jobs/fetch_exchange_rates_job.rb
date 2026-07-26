# frozen_string_literal: true

# Refreshes the `exchange_rates` table from the provider (D-04). Scheduled by
# sidekiq-cron from `config/schedule.yml`.
#
# **This job retries** — the opposite of the payment worker in D-08, which is
# `retry: false` because a retried charge is a second charge. Here the failure
# mode is the reverse: the rows already on file are perfectly usable, so the
# right response to a transient API failure is to try again later and, if the
# retries run out, log it and stop. It must never crash the app and must never
# blank a rate.
#
# Two rules keep that promise:
#
#   1. Nothing is written until every requested rate has been fetched, inverted
#      and validated. A partial or malformed payload leaves the table exactly as
#      it was, so a bad response cannot half-update the app's pricing.
#   2. ILS is skipped entirely. It is the base, it stays at 1.0, and it is never
#      requested from the API — the one rate that must not move cannot be moved.
class FetchExchangeRatesJob < ApplicationJob
  queue_as :default

  # The currencies the app quotes, minus the base.
  QUOTED_CURRENCIES = (CurrencyEnum::CURRENCIES.values - [ CurrencyEnum::BASE_CURRENCY ]).freeze

  ATTEMPTS = 5

  # Exhausting the retries is not an exception the app should see: the block
  # swallows it after logging, leaving the existing rows in place.
  retry_on FrankfurterClient::FetchError, wait: :polynomially_longer, attempts: ATTEMPTS do |job, error|
    Rails.logger.error(
      "[FetchExchangeRatesJob] giving up after #{ATTEMPTS} attempts; " \
      "exchange_rates left unchanged. #{error.class}: #{error.message}"
    )
  end

  # No arguments: sidekiq-cron enqueues it bare, and the provider is stubbed at
  # the HTTP layer in specs rather than injected — which keeps the client's own
  # request and parsing inside what these specs cover.
  def perform
    # The fetch time, not the payload's `date`. Frankfurter reports the ECB
    # publication date, which lags over weekends and ECB holidays — a Sunday
    # refresh would otherwise look two days stale and confuse any freshness
    # check. `fetched_at` answers "when did we last ask", which is the question
    # the app actually has.
    fetched_at = Time.current

    rates = FrankfurterClient.new.rate_to_ils_by_currency(quotes: QUOTED_CURRENCIES)

    persist(rates, fetched_at)

    Rails.logger.info(
      "[FetchExchangeRatesJob] refreshed #{rates.size} rates at #{fetched_at.iso8601}: " \
      "#{rates.map { |currency, rate| "#{currency}=#{rate.to_s('F')}" }.join(' ')}"
    )
  end

  private

  # One transaction for the whole set: either every rate advances to the same
  # `fetched_at` or none of them do.
  def persist(rates, fetched_at)
    ExchangeRate.transaction do
      rates.each do |currency, rate_to_ils|
        record = ExchangeRate.find_or_initialize_by(currency: currency)
        record.update!(rate_to_ils: rate_to_ils, fetched_at: fetched_at)
      end
    end
  end
end
