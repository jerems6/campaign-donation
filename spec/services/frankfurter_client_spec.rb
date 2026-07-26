# frozen_string_literal: true

require 'rails_helper'

RSpec.describe FrankfurterClient do
  subject(:client) { described_class.new }

  let(:quotes) { %w[USD CAD GBP] }
  let(:base_url) { Rails.application.config.x.exchange_rate_api_url }

  describe 'the request it makes' do
    before { stub_frankfurter_rates }

    it 'makes exactly one call, to /v2/rates on the configured base URL' do
      client.rate_to_ils_by_currency(quotes: quotes)

      expect(a_request(:get, "#{base_url}/v2/rates").with(query: { base: 'ILS', quotes: 'USD,CAD,GBP' }))
        .to have_been_made.once
    end

    it 'defaults to https://api.frankfurter.dev' do
      expect(base_url).to eq('https://api.frankfurter.dev')
    end

    it 'honours a base URL override, so a deploy can point elsewhere' do
      stub_request(:get, 'https://fx.example.test/v2/rates')
        .with(query: { base: 'ILS', quotes: 'USD,CAD,GBP' })
        .to_return(status: 200, body: recorded_frankfurter_body)

      described_class.new(base_url: 'https://fx.example.test').rate_to_ils_by_currency(quotes: quotes)

      expect(a_request(:get, 'https://fx.example.test/v2/rates').with(query: hash_including({})))
        .to have_been_made.once
    end

    it 'never asks the API about ILS — the base is fixed at 1 and must not move' do
      client.rate_to_ils_by_currency(quotes: %w[ILS USD CAD GBP])

      expect(a_request(:get, "#{base_url}/v2/rates").with(query: { base: 'ILS', quotes: 'USD,CAD,GBP' }))
        .to have_been_made.once
    end

    it 'makes no call at all when the base is the only currency asked for' do
      expect(client.rate_to_ils_by_currency(quotes: %w[ILS])).to eq({})
      expect(a_request(:get, %r{/v2/rates})).not_to have_been_made
    end
  end

  describe 'the inversion maths' do
    before { stub_frankfurter_rates }

    # The recorded response quotes the foreign currency *per one ILS*
    # (CAD 0.45966 means ₪1 buys C$0.45966). This app stores the reciprocal.
    it 'inverts each quoted rate into ILS-per-unit' do
      rates = client.rate_to_ils_by_currency(quotes: quotes)

      expect(rates).to eq(
        'USD' => BigDecimal('3.0622244'),   # 1 / 0.32656
        'CAD' => BigDecimal('2.17552104'),  # 1 / 0.45966
        'GBP' => BigDecimal('4.08580184')   # 1 / 0.24475
      )
    end

    it 'inverts in BigDecimal, never through a Float' do
      rates = client.rate_to_ils_by_currency(quotes: quotes)

      rates.each_value { |rate| expect(rate).to be_a(BigDecimal) }
    end

    it 'rounds to the 8 decimal places the column holds, so the stored value is deterministic' do
      rates = client.rate_to_ils_by_currency(quotes: quotes)

      rates.each_value do |rate|
        expect(rate).to eq(rate.round(described_class::RATE_SCALE))
      end
    end

    it 'inverts each rate against the recorded payload it came from' do
      recorded = recorded_frankfurter_rates.to_h { |row| [ row['quote'], row['rate'] ] }
      rates = client.rate_to_ils_by_currency(quotes: quotes)

      rates.each do |currency, rate_to_ils|
        expected = (BigDecimal(1) / BigDecimal(recorded.fetch(currency).to_s)).round(described_class::RATE_SCALE)
        expect(rate_to_ils).to eq(expected)
      end
    end

    it 'produces a rate the reference amounts convert sensibly at' do
      rates = client.rate_to_ils_by_currency(quotes: quotes)
      service = ExchangeRateService.new(rates: rates)

      expect(service.to_ils(Money.from_minor(5_000, 'GBP')).format(locale: :en)).to eq('₪204.29')
    end
  end

  describe 'failure' do
    it 'raises FetchError on a non-success status' do
      stub_frankfurter_failure(status: 503)

      expect { client.rate_to_ils_by_currency(quotes: quotes) }
        .to raise_error(described_class::FetchError, /503/)
    end

    it 'raises FetchError on a timeout' do
      stub_frankfurter_timeout

      expect { client.rate_to_ils_by_currency(quotes: quotes) }
        .to raise_error(described_class::FetchError, /failed/)
    end

    it 'raises FetchError on unparseable JSON' do
      stub_frankfurter_rates(body: '<html>maintenance</html>')

      expect { client.rate_to_ils_by_currency(quotes: quotes) }
        .to raise_error(described_class::FetchError, /unparseable/)
    end

    it 'raises FetchError when the payload is not the array of rate objects it should be' do
      stub_frankfurter_rates(body: '{"message":"bad request"}')

      expect { client.rate_to_ils_by_currency(quotes: quotes) }
        .to raise_error(described_class::FetchError, /expected an array/)
    end

    it 'raises rather than returning a partial set when a currency is missing' do
      stub_frankfurter_rates(body: [ { date: '2026-07-26', base: 'ILS', quote: 'USD', rate: 0.32656 } ].to_json)

      expect { client.rate_to_ils_by_currency(quotes: quotes) }
        .to raise_error(described_class::FetchError, /missing rates for CAD, GBP/)
    end

    it 'raises on a zero or negative rate rather than dividing by it' do
      body = recorded_frankfurter_rates.map { |row| row['quote'] == 'GBP' ? row.merge('rate' => 0) : row }

      stub_frankfurter_rates(body: body.to_json)

      expect { client.rate_to_ils_by_currency(quotes: quotes) }
        .to raise_error(described_class::FetchError, /not a positive finite number/)
    end

    it 'raises on a non-numeric rate' do
      body = recorded_frankfurter_rates.map { |row| row['quote'] == 'USD' ? row.merge('rate' => 'n/a') : row }

      stub_frankfurter_rates(body: body.to_json)

      expect { client.rate_to_ils_by_currency(quotes: quotes) }
        .to raise_error(described_class::FetchError, /not a number/)
    end
  end

  describe 'the recorded fixture itself' do
    it 'is a real provider response with the shape the client parses' do
      payload = recorded_frankfurter_rates

      expect(payload).to be_an(Array)
      expect(payload.map { |row| row['quote'] }).to match_array(quotes)
      payload.each do |row|
        expect(row).to include('date', 'base', 'quote', 'rate')
        expect(row['base']).to eq('ILS')
      end
    end
  end
end
