# frozen_string_literal: true

require 'rails_helper'

RSpec.describe ExchangeRate do
  subject(:exchange_rate) { create(:exchange_rate) }

  it 'has a valid factory' do
    expect(build(:exchange_rate)).to be_valid
  end

  describe 'enums' do
    it {
      is_expected.to define_enum_for(:currency)
        .with_values(ils: 'ILS', usd: 'USD', cad: 'CAD', gbp: 'GBP')
        .backed_by_column_of_type(:string)
    }
  end

  describe 'validations' do
    it { is_expected.to validate_presence_of(:fetched_at) }

    it 'allows only the four supported currencies (D-04)' do
      expect(build(:exchange_rate, currency: 'EUR')).to be_invalid
      expect(build(:exchange_rate, currency: :cad)).to be_valid
    end

    it 'holds one row per currency' do
      create(:exchange_rate, currency: :usd)

      expect(build(:exchange_rate, currency: :usd)).to be_invalid
      expect(build(:exchange_rate, currency: :gbp)).to be_valid
    end

    it 'requires a positive rate' do
      expect(build(:exchange_rate, rate_to_ils: 0)).to be_invalid
      expect(build(:exchange_rate, rate_to_ils: -1)).to be_invalid
    end
  end

  it 'stores the rate as a decimal, never a float' do
    rate = create(:exchange_rate, currency: :gbp, rate_to_ils: '4.71')

    expect(rate.reload.rate_to_ils).to be_a(BigDecimal)
    expect(rate.rate_to_ils).to eq(BigDecimal('4.71'))
  end
end
