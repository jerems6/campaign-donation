# frozen_string_literal: true

require 'rails_helper'

RSpec.describe FetchExchangeRatesJob do
  # What the recorded fixture inverts to (spec/fixtures/exchange_rates/README.md).
  def expected_rates
    {
      'USD' => BigDecimal('3.0622244'),
      'CAD' => BigDecimal('2.17552104'),
      'GBP' => BigDecimal('4.08580184')
    }
  end

  # The stale rows a refresh is supposed to replace — as db/seeds.rb writes them.
  def seed_fallback_rates(fetched_at: 3.days.ago)
    { 'ILS' => '1.0', 'USD' => '3.72', 'CAD' => '2.68', 'GBP' => '4.71' }.each do |currency, rate|
      create(:exchange_rate, currency: currency.downcase.to_sym, rate_to_ils: rate, fetched_at: fetched_at)
    end
  end

  def rate_for(currency) = ExchangeRate.find_by(currency: currency)

  # `retry_on` counts attempts in `exception_executions`, keyed by the rescued
  # exception list. Priming it puts the job on its final attempt so the
  # give-up branch runs without waiting out four real retries.
  def job_on_final_attempt
    described_class.new.tap do |job|
      job.exception_executions = { "[#{FrankfurterClient::FetchError}]" => described_class::ATTEMPTS - 1 }
    end
  end

  describe 'success' do
    before { seed_fallback_rates }

    it 'refreshes every non-base rate from the provider' do
      stub_frankfurter_rates

      described_class.perform_now

      expected_rates.each do |currency, expected|
        expect(rate_for(currency).rate_to_ils).to eq(expected)
      end
    end

    it 'creates rows that were not there before' do
      ExchangeRate.where(currency: %w[USD CAD GBP]).delete_all
      stub_frankfurter_rates

      expect { described_class.perform_now }.to change(ExchangeRate, :count).by(3)
      expect(rate_for('GBP').rate_to_ils).to eq(BigDecimal('4.08580184'))
    end

    it 'leaves ILS entirely alone — it is the base and stays at 1.0' do
      stub_frankfurter_rates
      before_ils = rate_for('ILS')

      described_class.perform_now

      expect(rate_for('ILS').rate_to_ils).to eq(BigDecimal('1.0'))
      expect(rate_for('ILS').fetched_at).to eq(before_ils.fetched_at)
      expect(rate_for('ILS').updated_at).to eq(before_ils.updated_at)
    end

    it 'makes exactly one call to the provider' do
      stub_frankfurter_rates

      described_class.perform_now

      expect(a_request(:get, %r{/v2/rates})).to have_been_made.once
    end

    it 'stamps fetched_at with the fetch time, not the API date field' do
      # The recorded payload's `date` is the ECB publication date, which lags
      # over weekends and holidays. Freeze time well away from it so the two
      # cannot be confused.
      now = Time.utc(2026, 8, 3, 9, 30)
      stub_frankfurter_rates

      travel_to(now) { described_class.perform_now }

      api_date = Date.parse(recorded_frankfurter_rates.first['date'])
      expect(api_date).to eq(Date.new(2026, 7, 26))

      %w[USD CAD GBP].each do |currency|
        expect(rate_for(currency).fetched_at).to eq(now)
        expect(rate_for(currency).fetched_at.to_date).not_to eq(api_date)
      end
    end

    it 'gives every refreshed row the same fetched_at' do
      stub_frankfurter_rates

      described_class.perform_now

      expect(ExchangeRate.where(currency: %w[USD CAD GBP]).pluck(:fetched_at).uniq.size).to eq(1)
    end

    it 'writes rates the service can then convert with' do
      stub_frankfurter_rates

      described_class.perform_now

      expect(ExchangeRateService.to_ils(Money.from_minor(5_000, 'GBP')))
        .to eq(Money.from_minor(20_429, 'ILS'))
    end
  end

  describe 'failure' do
    before { seed_fallback_rates(fetched_at: Time.utc(2026, 7, 1, 12)) }

    def existing_rows
      ExchangeRate.order(:currency).pluck(:currency, :rate_to_ils, :fetched_at)
    end

    it 'does not raise out of the job when the API is down' do
      stub_frankfurter_failure(status: 503)

      expect { described_class.perform_now }.not_to raise_error
    end

    it 'retries rather than giving up on the first transient failure' do
      stub_frankfurter_failure(status: 503)

      expect { described_class.perform_now }.to have_enqueued_job(described_class)
    end

    it 'leaves every existing row untouched when the API is down' do
      stub_frankfurter_failure(status: 503)
      before_rows = existing_rows

      described_class.perform_now

      expect(existing_rows).to eq(before_rows)
    end

    it 'leaves every existing row untouched on a timeout' do
      stub_frankfurter_timeout
      before_rows = existing_rows

      described_class.perform_now

      expect(existing_rows).to eq(before_rows)
    end

    it 'blanks nothing when the payload is only partly usable' do
      # USD parses, CAD and GBP are missing. Nothing at all may be written:
      # a half-refreshed table would price two currencies at last week's rate
      # and one at today's.
      stub_frankfurter_rates(body: [ { date: '2026-07-26', base: 'ILS', quote: 'USD', rate: 0.32656 } ].to_json)
      before_rows = existing_rows

      described_class.perform_now

      expect(existing_rows).to eq(before_rows)
      expect(rate_for('USD').rate_to_ils).to eq(BigDecimal('3.72'))
    end

    it 'blanks nothing when a single rate is unusable' do
      body = recorded_frankfurter_rates.map { |row| row['quote'] == 'GBP' ? row.merge('rate' => 0) : row }
      stub_frankfurter_rates(body: body.to_json)
      before_rows = existing_rows

      described_class.perform_now

      expect(existing_rows).to eq(before_rows)
    end

    it 'logs and stops once the retries are exhausted, without raising' do
      stub_frankfurter_failure(status: 503)
      allow(Rails.logger).to receive(:error)

      expect { job_on_final_attempt.perform_now }.not_to raise_error

      expect(Rails.logger).to have_received(:error).with(/giving up after 5 attempts/)
    end

    it 'enqueues no further retry once the retries are exhausted' do
      stub_frankfurter_failure(status: 503)

      expect { job_on_final_attempt.perform_now }.not_to have_enqueued_job(described_class)
    end

    it 'still leaves the rows intact on the final attempt' do
      stub_frankfurter_failure(status: 503)
      before_rows = existing_rows

      job_on_final_attempt.perform_now

      expect(existing_rows).to eq(before_rows)
    end

    it 'still converts off the seeded fallbacks after a failed refresh' do
      stub_frankfurter_failure(status: 503)

      described_class.perform_now

      expect(ExchangeRateService.to_ils(Money.from_minor(5_000, 'GBP')))
        .to eq(Money.from_minor(23_550, 'ILS')) # £50 at the fallback 4.71
    end
  end

  describe 'scheduling' do
    it 'is registered in config/schedule.yml for sidekiq-cron' do
      schedule = YAML.load_file(Rails.root.join('config/schedule.yml'))
      entry = schedule.fetch('fetch_exchange_rates')

      expect(entry['class']).to eq(described_class.name)
      expect(entry['queue']).to eq('default')
      expect(Fugit.parse_cron(entry['cron'])).to be_present
    end

    it 'enqueues onto the default queue with no arguments' do
      expect { described_class.perform_later }
        .to have_enqueued_job(described_class).with(no_args).on_queue('default')
    end

    it 'quotes the three non-base currencies' do
      expect(described_class::QUOTED_CURRENCIES).to contain_exactly('USD', 'CAD', 'GBP')
      expect(described_class::QUOTED_CURRENCIES).not_to include(CurrencyEnum::BASE_CURRENCY)
    end
  end
end
