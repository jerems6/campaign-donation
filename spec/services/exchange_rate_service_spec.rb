# frozen_string_literal: true

require 'rails_helper'

RSpec.describe ExchangeRateService do
  # The rates the recorded Frankfurter fixture inverts to (see
  # spec/fixtures/exchange_rates/README.md). ILS is the base and has no row of
  # its own in these specs on purpose — the service must not need one.
  def recorded_rates
    { 'USD' => '3.0622244', 'CAD' => '2.17552104', 'GBP' => '4.08580184' }
  end

  def seed_rates(rates = recorded_rates)
    rates.each { |currency, rate| create(:exchange_rate, currency: currency.downcase.to_sym, rate_to_ils: rate) }
  end

  def money(minor, currency) = Money.from_minor(minor, currency)

  describe '#rate_to_ils' do
    it 'returns exactly 1 for the base currency without consulting the table' do
      expect(described_class.new(rates: {}).rate_to_ils('ILS')).to eq(BigDecimal(1))
    end

    it 'reads the stored rate as a BigDecimal' do
      seed_rates

      rate = described_class.new.rate_to_ils('GBP')

      expect(rate).to be_a(BigDecimal)
      expect(rate).to eq(BigDecimal('4.08580184'))
    end

    it 'accepts the enum key as well as the ISO code' do
      seed_rates

      expect(described_class.new.rate_to_ils(:usd)).to eq(described_class.new.rate_to_ils('USD'))
    end

    it 'raises rather than assuming par when the currency has no row' do
      expect { described_class.new.rate_to_ils('GBP') }
        .to raise_error(described_class::MissingRateError, /GBP/)
    end
  end

  describe '#convert' do
    before { seed_rates }

    let(:service) { described_class.new }

    it 'converts every currency into ILS' do
      expect(service.to_ils(money(5_000, 'USD'))).to eq(money(15_311, 'ILS'))  # $50    => ₪153.11
      expect(service.to_ils(money(5_000, 'CAD'))).to eq(money(10_878, 'ILS'))  # C$50   => ₪108.78
      expect(service.to_ils(money(5_000, 'GBP'))).to eq(money(20_429, 'ILS'))  # £50    => ₪204.29
      expect(service.to_ils(money(18_000, 'ILS'))).to eq(money(18_000, 'ILS')) # ₪180   => ₪180
    end

    it 'converts ILS into every currency' do
      ils = money(18_000, 'ILS') # ₪180

      expect(service.convert(ils, to: 'USD')).to eq(money(5_878, 'USD'))
      expect(service.convert(ils, to: 'CAD')).to eq(money(8_274, 'CAD'))
      expect(service.convert(ils, to: 'GBP')).to eq(money(4_405, 'GBP'))
      expect(service.convert(ils, to: 'ILS')).to eq(ils)
    end

    it 'converts between two non-base currencies, via ILS' do
      expect(service.convert(money(5_000, 'GBP'), to: 'USD')).to eq(money(6_671, 'USD'))
      expect(service.convert(money(5_000, 'USD'), to: 'GBP')).to eq(money(3_747, 'GBP'))
      expect(service.convert(money(5_000, 'CAD'), to: 'GBP')).to eq(money(2_662, 'GBP'))
    end

    it 'returns a Money in the target currency' do
      converted = service.convert(money(5_000, 'GBP'), to: :usd)

      expect(converted).to be_a(Money)
      expect(converted.currency).to eq('USD')
      expect(converted.amount_minor).to be_a(Integer)
    end

    it 'is the identity for the same currency even with an empty rate table' do
      empty = described_class.new(rates: {})

      expect(empty.convert(money(5_000, 'GBP'), to: 'GBP')).to eq(money(5_000, 'GBP'))
    end

    it 'raises when the source or the target has no rate on file' do
      ExchangeRate.where(currency: 'GBP').delete_all

      expect { service.convert(money(5_000, 'GBP'), to: 'ILS') }
        .to raise_error(described_class::MissingRateError, /GBP/)
      expect { service.convert(money(18_000, 'ILS'), to: 'GBP') }
        .to raise_error(described_class::MissingRateError, /GBP/)
    end

    it 'converts a very large amount without drift' do
      # ₪5,000,000 — the campaign goal — at a rate that divides exactly.
      exact = described_class.new(rates: { 'USD' => '4' })

      expect(exact.convert(money(500_000_000, 'ILS'), to: 'USD')).to eq(money(125_000_000, 'USD'))
    end
  end

  describe 'rounding edges' do
    it 'rounds a half minor unit away from zero, not to even' do
      # 1 cent at 2.5 lands on exactly 2.5 agorot. Half-up gives 3; banker's
      # rounding would give 2. 3 cents lands on 7.5 and both give 8 — the pair
      # is what pins the mode down.
      service = described_class.new(rates: { 'USD' => '2.5' })

      expect(service.to_ils(Money.from_minor(1, 'USD'))).to eq(Money.from_minor(3, 'ILS'))
      expect(service.to_ils(Money.from_minor(3, 'USD'))).to eq(Money.from_minor(8, 'ILS'))
    end

    it 'rounds a half minor unit away from zero when dividing too' do
      # 1 agora at 2.0 lands on exactly 0.5 cents. Half-up gives 1; truncation
      # or banker's rounding would give 0.
      service = described_class.new(rates: { 'USD' => '2' })

      expect(service.convert(Money.from_minor(1, 'ILS'), to: 'USD')).to eq(Money.from_minor(1, 'USD'))
      expect(service.convert(Money.from_minor(3, 'ILS'), to: 'USD')).to eq(Money.from_minor(2, 'USD'))
    end

    it 'never returns a fractional minor unit, however awkward the rate' do
      service = described_class.new(rates: { 'GBP' => '4.08580184' })

      (1..50).each do |minor|
        converted = service.to_ils(Money.from_minor(minor, 'GBP'))
        expect(converted.amount_minor).to be_a(Integer)
      end
    end

    it 'does not promise a lossless round trip' do
      # Honest about the arithmetic: ₪1 to GBP and back is off by an agora,
      # because a single pence cannot represent it. Anything that must balance
      # has to use the snapshotted ILS figure, not a re-conversion.
      service = described_class.new(rates: { 'GBP' => '4.08580184' })

      there = service.convert(Money.from_minor(100, 'ILS'), to: 'GBP')
      back  = service.to_ils(there)

      expect(there).to eq(Money.from_minor(24, 'GBP'))
      expect(back).to eq(Money.from_minor(98, 'ILS'))
    end
  end

  describe 'class-level shortcuts' do
    before { seed_rates }

    it 'delegates to a throwaway instance' do
      expect(described_class.rate_to_ils('USD')).to eq(BigDecimal('3.0622244'))
      expect(described_class.to_ils(money(5_000, 'USD'))).to eq(money(15_311, 'ILS'))
      expect(described_class.convert(money(5_000, 'GBP'), to: 'USD')).to eq(money(6_671, 'USD'))
    end
  end

  describe 'rate caching within an instance' do
    it 'reads the table once, so one request prices every amount at one set of rates' do
      seed_rates
      service = described_class.new
      service.rate_to_ils('USD')

      ExchangeRate.find_by(currency: 'USD').update!(rate_to_ils: '99.0')

      expect(service.rate_to_ils('USD')).to eq(BigDecimal('3.0622244'))
      expect(described_class.new.rate_to_ils('USD')).to eq(BigDecimal('99.0'))
    end
  end
end
