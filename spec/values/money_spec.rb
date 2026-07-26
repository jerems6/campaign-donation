# frozen_string_literal: true

require 'rails_helper'

RSpec.describe Money do
  describe 'construction' do
    it 'holds minor units as an Integer' do
      money = described_class.from_minor(18_000, 'ILS')

      expect(money.amount_minor).to eq(18_000)
      expect(money.amount_minor).to be_a(Integer)
      expect(money.currency).to eq('ILS')
    end

    it 'accepts a lowercase or symbolic currency and stores the ISO code' do
      expect(described_class.from_minor(100, :gbp).currency).to eq('GBP')
      expect(described_class.from_minor(100, 'usd').currency).to eq('USD')
    end

    it 'rejects a currency the app does not support' do
      expect { described_class.from_minor(100, 'EUR') }
        .to raise_error(described_class::UnsupportedCurrencyError, /EUR/)
    end

    it 'rejects a non-integer minor amount' do
      expect { described_class.from_minor(180.5, 'ILS') }.to raise_error(ArgumentError)
      expect { described_class.from_minor('180', 'ILS') }.to raise_error(ArgumentError)
    end

    it 'is frozen and compares by value' do
      expect(described_class.from_minor(100, 'ILS')).to be_frozen
      expect(described_class.from_minor(100, 'ILS')).to eq(described_class.from_minor(100, 'ILS'))
      expect(described_class.from_minor(100, 'ILS')).not_to eq(described_class.from_minor(100, 'USD'))
    end
  end

  describe 'the no-Float guarantee' do
    it 'refuses a Float major amount outright rather than rounding it' do
      expect { described_class.from_major(50.25, 'GBP') }
        .to raise_error(ArgumentError, /will not take a Float/)
    end

    it 'refuses to be multiplied by a Float' do
      expect { described_class.from_minor(18_000, 'ILS') * 1.5 }
        .to raise_error(ArgumentError, /Float/)
    end

    it 'exposes no #to_f' do
      expect(described_class.from_minor(18_000, 'ILS')).not_to respond_to(:to_f)
    end

    it 'exposes the major amount as an exact BigDecimal' do
      decimal = described_class.from_minor(18_050, 'ILS').to_d

      expect(decimal).to be_a(BigDecimal)
      expect(decimal).to eq(BigDecimal('180.5'))
    end

    it 'builds from exact major-unit types' do
      expect(described_class.from_major(180, 'ILS').amount_minor).to eq(18_000)
      expect(described_class.from_major('180.45', 'ILS').amount_minor).to eq(18_045)
      expect(described_class.from_major(BigDecimal('180.45'), 'ILS').amount_minor).to eq(18_045)
      expect(described_class.from_major(Rational(1, 3), 'ILS').amount_minor).to eq(33)
    end

    it 'keeps a value a Float would have mangled' do
      # 0.1 + 0.2 == 0.30000000000000004 in binary floating point. Exact
      # decimals give the agora that arithmetic loses.
      sum = described_class.from_major('0.1', 'ILS') + described_class.from_major('0.2', 'ILS')

      expect(sum.amount_minor).to eq(30)
    end
  end

  describe 'rounding' do
    it 'rounds half away from zero on the minor unit' do
      expect(described_class.from_major('1.005', 'USD').amount_minor).to eq(101)
      expect(described_class.from_major('1.004', 'USD').amount_minor).to eq(100)
      expect(described_class.from_major('-1.005', 'USD').amount_minor).to eq(-101)
    end

    it 'rounds a scaled amount rather than truncating it' do
      expect((described_class.from_minor(333, 'ILS') * BigDecimal('0.5')).amount_minor).to eq(167)
    end
  end

  describe 'arithmetic' do
    let(:one_eighty) { described_class.from_minor(18_000, 'ILS') }

    it 'adds and subtracts within a currency' do
      expect(one_eighty + described_class.from_minor(2_000, 'ILS')).to eq(described_class.from_minor(20_000, 'ILS'))
      expect(one_eighty - described_class.from_minor(2_000, 'ILS')).to eq(described_class.from_minor(16_000, 'ILS'))
      expect(-one_eighty).to eq(described_class.from_minor(-18_000, 'ILS'))
    end

    it 'refuses to mix currencies' do
      expect { one_eighty + described_class.from_minor(100, 'USD') }
        .to raise_error(described_class::IncompatibleCurrencyError)
    end

    it 'scales by an integer count — 36 monthly installments of ₪180' do
      expect((one_eighty * 36).amount_minor).to eq(648_000)
    end

    it 'orders within a currency and refuses to order across currencies' do
      expect(one_eighty).to be > described_class.from_minor(100, 'ILS')
      expect(one_eighty <=> described_class.from_minor(100, 'USD')).to be_nil
    end
  end

  describe '#format' do
    it 'renders each currency in en with the symbol first' do
      expect(described_class.from_minor(18_000, 'ILS').format(locale: :en)).to eq('₪180')
      expect(described_class.from_minor(5_000, 'USD').format(locale: :en)).to eq('$50')
      expect(described_class.from_minor(5_000, 'CAD').format(locale: :en)).to eq('C$50')
      expect(described_class.from_minor(5_000, 'GBP').format(locale: :en)).to eq('£50')
    end

    it 'renders each currency in he with the symbol last, per CLDR he-IL' do
      expect(described_class.from_minor(18_000, 'ILS').format(locale: :he)).to eq('180 ₪')
      expect(described_class.from_minor(5_000, 'USD').format(locale: :he)).to eq('50 $')
      expect(described_class.from_minor(5_000, 'CAD').format(locale: :he)).to eq('50 C$')
      expect(described_class.from_minor(5_000, 'GBP').format(locale: :he)).to eq('50 £')
    end

    it 'omits the minor units when there are none and shows both when there are' do
      expect(described_class.from_minor(5_000, 'USD').format(locale: :en)).to eq('$50')
      expect(described_class.from_minor(5_005, 'USD').format(locale: :en)).to eq('$50.05')
      expect(described_class.from_minor(5_050, 'USD').format(locale: :en)).to eq('$50.50')
    end

    it 'groups thousands — the campaign goal is ₪5,000,000' do
      expect(described_class.from_minor(500_000_000, 'ILS').format(locale: :en)).to eq('₪5,000,000')
      expect(described_class.from_minor(500_000_000, 'ILS').format(locale: :he)).to eq('5,000,000 ₪')
    end

    it 'renders zero and negative amounts' do
      expect(described_class.zero('ILS').format(locale: :en)).to eq('₪0')
      expect(described_class.from_minor(-18_050, 'ILS').format(locale: :en)).to eq('₪-180.50')
    end

    it 'defaults to the current locale' do
      I18n.with_locale(:he) do
        expect(described_class.from_minor(18_000, 'ILS').format).to eq('180 ₪')
      end
    end

    it 'leaves I18n.locale as it found it' do
      expect { described_class.from_minor(1, 'ILS').format(locale: :he) }.not_to change(I18n, :locale)
    end
  end
end
