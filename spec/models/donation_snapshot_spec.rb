# frozen_string_literal: true

require 'rails_helper'

# D-04's snapshotting rule, kept in its own file so the Phase 1 model spec stays
# about structure. The rule: `fx_rate_to_ils` and `amount_ils_minor` are written
# once, at creation, and a later rate change never restates a historical row.
RSpec.describe Donation, 'exchange-rate snapshotting (D-04)' do
  let(:campaign) { create(:campaign) }

  def seed_rate(currency, rate)
    ExchangeRate.find_or_initialize_by(currency: currency)
                .update!(rate_to_ils: rate, fetched_at: Time.current)
  end

  # Deliberately no fx columns: this is a donation as the Phase 6 form will
  # submit it, with only the amount and the currency the donor chose.
  def new_donation(attributes = {})
    build(:donation, :snapshotted, **attributes, campaign: campaign)
  end

  describe 'at creation' do
    before do
      seed_rate('USD', '3.0622244')
      seed_rate('CAD', '2.17552104')
      seed_rate('GBP', '4.08580184')
    end

    it 'snapshots the rate and the ILS equivalent for a GBP donation' do
      donation = new_donation(currency: :gbp, amount_minor: 5_000) # £50

      expect(donation.save).to be(true)

      expect(donation.reload.fx_rate_to_ils).to eq(BigDecimal('4.08580184'))
      expect(donation.amount_ils_minor).to eq(20_429)
      expect(donation.amount_ils_minor).to be_an(Integer)
    end

    it 'snapshots each of the four currencies' do
      expected = {
        ils: [ 18_000, BigDecimal('1.0'), 18_000 ],
        usd: [ 5_000,  BigDecimal('3.0622244'),  15_311 ],
        cad: [ 5_000,  BigDecimal('2.17552104'), 10_878 ],
        gbp: [ 5_000,  BigDecimal('4.08580184'), 20_429 ]
      }

      expected.each do |currency, (amount_minor, rate, ils_minor)|
        donation = new_donation(currency: currency, amount_minor: amount_minor)
        donation.save!

        expect(donation.fx_rate_to_ils).to eq(rate), "wrong rate for #{currency}"
        expect(donation.amount_ils_minor).to eq(ils_minor), "wrong ILS amount for #{currency}"
      end
    end

    it 'snapshots the base currency at exactly 1 with the amount unchanged' do
      donation = new_donation(currency: :ils, amount_minor: 18_000)
      donation.save!

      expect(donation.fx_rate_to_ils).to eq(BigDecimal(1))
      expect(donation.amount_ils_minor).to eq(donation.amount_minor)
    end

    it 'snapshots an ILS donation even with an empty rate table' do
      ExchangeRate.delete_all

      donation = new_donation(currency: :ils, amount_minor: 18_000)

      expect(donation.save).to be(true)
      expect(donation.fx_rate_to_ils).to eq(BigDecimal(1))
    end

    it 'stores columns that re-derive each other, so a row is self-explaining' do
      donation = new_donation(currency: :usd, amount_minor: 5_000)
      donation.save!

      recomputed = (BigDecimal(donation.amount_minor) * donation.fx_rate_to_ils).round
      expect(recomputed).to eq(donation.amount_ils_minor)
    end

    it 'honours values the caller supplied rather than overwriting them' do
      # This is what lets a Phase 3 recurring installment inherit the rate its
      # plan was priced at instead of picking up today's.
      donation = new_donation(currency: :gbp, amount_minor: 5_000)
      donation.fx_rate_to_ils = BigDecimal('4.71')
      donation.amount_ils_minor = 23_550

      donation.save!

      expect(donation.reload.fx_rate_to_ils).to eq(BigDecimal('4.71'))
      expect(donation.amount_ils_minor).to eq(23_550)
    end
  end

  describe 'when the currency has no rate on file' do
    before { ExchangeRate.delete_all }

    it 'refuses to create the donation rather than pricing it at par' do
      donation = new_donation(currency: :gbp, amount_minor: 5_000)

      expect(donation.save).to be(false)
      expect(donation.errors[:currency]).to include('has no exchange rate on file')
    end

    it 'persists nothing' do
      expect { new_donation(currency: :gbp, amount_minor: 5_000).save }
        .not_to change(described_class, :count)
    end
  end

  describe 'a later rate change' do
    before { seed_rate('GBP', '4.08580184') }

    it 'does not restate a historical donation' do
      donation = new_donation(currency: :gbp, amount_minor: 5_000)
      donation.save!

      seed_rate('GBP', '9.99999999')

      expect(donation.reload.fx_rate_to_ils).to eq(BigDecimal('4.08580184'))
      expect(donation.amount_ils_minor).to eq(20_429)
      expect(donation.money_ils).to eq(Money.from_minor(20_429, 'ILS'))
    end

    it 'does not restate it when the donation is saved again for another reason' do
      donation = new_donation(currency: :gbp, amount_minor: 5_000)
      donation.save!

      seed_rate('GBP', '9.99999999')
      donation.update!(status: :paid)

      expect(donation.reload.fx_rate_to_ils).to eq(BigDecimal('4.08580184'))
      expect(donation.amount_ils_minor).to eq(20_429)
    end

    it 'prices a new donation at the new rate, so only history is frozen' do
      old = new_donation(currency: :gbp, amount_minor: 5_000)
      old.save!

      seed_rate('GBP', '5.0')
      fresh = new_donation(currency: :gbp, amount_minor: 5_000)
      fresh.save!

      expect(old.amount_ils_minor).to eq(20_429)
      expect(fresh.amount_ils_minor).to eq(25_000)
    end

    it 'leaves the two donations summing to what was actually raised at the time' do
      # The progress bar adds amount_ils_minor, so it must not move under it
      # when a rate does.
      new_donation(currency: :gbp, amount_minor: 5_000, status: :paid).save!
      seed_rate('GBP', '5.0')
      new_donation(currency: :gbp, amount_minor: 5_000, status: :paid).save!

      expect(described_class.paid.sum(:amount_ils_minor)).to eq(20_429 + 25_000)
    end
  end

  describe '#money and #money_ils' do
    before { seed_rate('GBP', '4.08580184') }

    it 'returns the donor-facing amount in its own currency' do
      donation = new_donation(currency: :gbp, amount_minor: 5_000)
      donation.save!

      expect(donation.money).to eq(Money.from_minor(5_000, 'GBP'))
      expect(donation.money.format(locale: :en)).to eq('£50')
      expect(donation.money.format(locale: :he)).to eq('50 £')
    end

    it 'returns the snapshotted ILS approximation the card shows alongside it' do
      donation = new_donation(currency: :gbp, amount_minor: 5_000)
      donation.save!

      expect(donation.money_ils.format(locale: :en)).to eq('₪204.29')
      expect(donation.money_ils.format(locale: :he)).to eq('204.29 ₪')
    end

    it 'reads money_ils off the column rather than reconverting' do
      donation = new_donation(currency: :gbp, amount_minor: 5_000)
      donation.save!
      seed_rate('GBP', '9.99999999')

      expect(donation.money_ils).to eq(Money.from_minor(20_429, 'ILS'))
    end

    it 'is nil before an amount and currency are set' do
      expect(described_class.new.money).to be_nil
      expect(described_class.new.money_ils).to be_nil
    end
  end
end
