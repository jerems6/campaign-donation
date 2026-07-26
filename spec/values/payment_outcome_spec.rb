# frozen_string_literal: true

require 'rails_helper'

RSpec.describe PaymentOutcome do
  describe '.resolve' do
    context 'when the deployment allows the override (D-08)' do
      # The test environment has the flag on; state it anyway so the contrast
      # with the block below is on the page rather than in a config file.
      around { |example| with_x_config(allow_payment_outcome_override: true) { example.run } }

      it 'settles on paid when nothing asked for anything else' do
        expect(described_class.resolve(nil)).to eq('paid')
        expect(described_class.resolve('')).to eq('paid')
      end

      it 'honours an explicit failure' do
        expect(described_class.resolve('failed')).to eq('failed')
      end

      it 'honours an explicit success' do
        expect(described_class.resolve('paid')).to eq('paid')
      end

      it 'accepts the param as a URL really carries it' do
        expect(described_class.resolve('  FAILED ')).to eq('failed')
        expect(described_class.resolve(:failed)).to eq('failed')
      end

      it 'ignores anything it does not recognise rather than guessing' do
        expect(described_class.resolve('refunded')).to eq('paid')
        expect(described_class.resolve('pending')).to eq('paid')
        expect(described_class.resolve(true)).to eq('paid')
        expect(described_class.resolve(%w[failed])).to eq('paid')
      end
    end

    context 'when the deployment does not allow the override (D-08)' do
      around { |example| with_x_config(allow_payment_outcome_override: false) { example.run } }

      it 'ignores the param entirely — a charge cannot be talked into failing' do
        expect(described_class.resolve('failed')).to eq('paid')
        expect(described_class.resolve('FAILED')).to eq('paid')
        expect(described_class.resolve(nil)).to eq('paid')
      end

      it 'reports that the override is not allowed' do
        expect(described_class).not_to be_override_allowed
      end
    end
  end

  it 'defaults to paid, because there is no real gateway to fail' do
    expect(described_class::DEFAULT).to eq('paid')
  end
end
