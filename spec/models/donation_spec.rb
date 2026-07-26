# frozen_string_literal: true

require 'rails_helper'

RSpec.describe Donation do
  subject(:donation) { create(:donation) }

  it 'has a valid factory' do
    expect(build(:donation)).to be_valid
  end

  describe 'associations' do
    it { is_expected.to belong_to(:campaign) }
    it { is_expected.to belong_to(:recurring_plan).optional }
    it { is_expected.to have_one(:dedication).dependent(:destroy) }

    it 'holds its dedication polymorphically' do
      donation = create(:donation, :with_dedication)

      expect(donation.dedication.dedicatable).to eq(donation)
      expect(donation.dedication.dedicatable_type).to eq('Donation')
    end
  end

  describe 'enums' do
    it {
      is_expected.to define_enum_for(:status)
        .with_values(pending: 'pending', paid: 'paid', failed: 'failed')
        .backed_by_column_of_type(:string)
    }

    it {
      is_expected.to define_enum_for(:currency)
        .with_values(ils: 'ILS', usd: 'USD', cad: 'CAD', gbp: 'GBP')
        .backed_by_column_of_type(:string)
    }

    it {
      is_expected.to define_enum_for(:privacy)
        .with_values(
          public_donation: 'public_donation',
          name_only: 'name_only',
          amount_only: 'amount_only'
        )
        .backed_by_column_of_type(:string)
    }

    it 'starts out pending and public' do
      expect(described_class.new.status).to eq('pending')
      expect(described_class.new.privacy).to eq('public_donation')
    end
  end

  describe 'validations' do
    it { is_expected.to validate_presence_of(:scheduled_on) }

    it 'requires positive integer money in minor units' do
      expect(build(:donation, amount_minor: 0)).to be_invalid
      expect(build(:donation, amount_ils_minor: 0)).to be_invalid
      expect(build(:donation, amount_minor: 5_000, amount_ils_minor: 23_550)).to be_valid
    end

    it 'requires a positive fx rate snapshot (D-04)' do
      expect(build(:donation, fx_rate_to_ils: 0)).to be_invalid
      expect(build(:donation, fx_rate_to_ils: -1)).to be_invalid
    end

    it 'fills a missing fx rate in rather than rejecting the donation (D-04)' do
      # Phase 2 snapshots the rate at creation, so a nil is a value the model
      # supplies, not one it refuses. The presence check still bites on update,
      # and a currency with no rate on file is still rejected — see
      # spec/models/donation_snapshot_spec.rb.
      donation = build(:donation, currency: :ils, fx_rate_to_ils: nil, amount_ils_minor: nil)

      expect(donation).to be_valid
      expect(donation.fx_rate_to_ils).to eq(BigDecimal(1))

      persisted = create(:donation)
      persisted.fx_rate_to_ils = nil
      expect(persisted).to be_invalid
    end

    it 'requires the donor details captured on step 2 (D-06)' do
      expect(build(:donation, donor_email: 'not-an-email')).to be_invalid
      expect(build(:donation, donor_first_name: nil)).to be_invalid
      expect(build(:donation, donor_phone: nil)).to be_invalid
    end

    it 'requires the receipt name and ID only when the donor asked for them' do
      expect(build(:donation, donor_receipt_name_differs: true)).to be_invalid
      expect(build(:donation, :different_receipt_name)).to be_valid
    end
  end

  describe 'one-time versus recurring (D-03)' do
    it 'is one-time when it has no plan, and carries no installment number' do
      expect(donation).to be_one_time
      expect(donation).not_to be_recurring
      expect(donation.installment_number).to be_nil
    end

    it 'rejects an installment number on a one-time donation' do
      expect(build(:donation, installment_number: 1)).to be_invalid
    end

    it 'requires an installment number on a plan installment' do
      plan = create(:recurring_plan)

      expect(build(:donation, campaign: plan.campaign, recurring_plan: plan)).to be_invalid
      expect(build(:donation, campaign: plan.campaign, recurring_plan: plan,
                              installment_number: 1)).to be_valid
    end

    it 'refuses an installment number beyond the length of the plan' do
      plan = create(:recurring_plan, months: 12)

      expect(build(:donation, campaign: plan.campaign, recurring_plan: plan,
                              installment_number: 12)).to be_valid
      expect(build(:donation, campaign: plan.campaign, recurring_plan: plan,
                              installment_number: 13)).to be_invalid
    end

    it 'refuses two donations for the same installment of a plan' do
      plan = create(:recurring_plan)
      create(:donation, campaign: plan.campaign, recurring_plan: plan, installment_number: 1)

      expect(build(:donation, campaign: plan.campaign, recurring_plan: plan,
                              installment_number: 1)).to be_invalid
      expect(build(:donation, campaign: plan.campaign, recurring_plan: plan,
                              installment_number: 2)).to be_valid
    end

    it 'refuses a plan belonging to a different campaign' do
      plan = create(:recurring_plan)

      expect(build(:donation, campaign: create(:campaign), recurring_plan: plan,
                              installment_number: 1)).to be_invalid
    end

    it 'accepts the whole 36-installment shape a long plan produces' do
      plan = create(:recurring_plan, :longest)
      installments = (1..plan.months).map do |number|
        create(:donation, campaign: plan.campaign, recurring_plan: plan,
                          installment_number: number, scheduled_on: number.months.from_now.to_date)
      end

      expect(installments.size).to eq(36)
      expect(plan.reload.donations.count).to eq(36)
      expect(plan.donations).to all(be_pending)
    end
  end

  describe '.paid' do
    it 'returns only paid donations' do
      paid = create(:donation, :paid)
      create(:donation)
      create(:donation, :failed)

      expect(described_class.paid).to contain_exactly(paid)
    end
  end

  describe '.publicly_visible' do
    it 'excludes pending and failed donations (D-03, D-08)' do
      paid = create(:donation, :paid)
      create(:donation, status: :pending)
      create(:donation, :failed)

      expect(described_class.publicly_visible).to contain_exactly(paid)
    end

    it 'includes every privacy mode — masking is the serializer\'s job (D-07)' do
      donations = [
        create(:donation, :paid),
        create(:donation, :paid, :name_only),
        create(:donation, :paid, :amount_only)
      ]

      expect(described_class.publicly_visible).to match_array(donations)
    end

    it 'returns the newest first' do
      older = create(:donation, :paid, created_at: 3.days.ago)
      newest = create(:donation, :paid, created_at: 1.hour.ago)
      middle = create(:donation, :paid, created_at: 1.day.ago)

      expect(described_class.publicly_visible).to eq([newest, middle, older])
    end
  end

  describe 'privacy (D-07)' do
    it 'exposes name and amount for a public donation' do
      donation = build(:donation, privacy: :public_donation)

      expect(donation.show_donor_name?).to be(true)
      expect(donation.show_amount?).to be(true)
    end

    it 'hides the amount for name_only' do
      donation = build(:donation, :name_only)

      expect(donation.show_donor_name?).to be(true)
      expect(donation.show_amount?).to be(false)
    end

    it 'hides the name for amount_only' do
      donation = build(:donation, :amount_only)

      expect(donation.show_donor_name?).to be(false)
      expect(donation.show_amount?).to be(true)
    end

    it 'rejects an unknown privacy mode — there is no anonymous option' do
      expect(build(:donation, privacy: 'anonymous')).to be_invalid
    end
  end

  it 'keeps money in integer minor units and the rate as a decimal' do
    donation = create(:donation, :in_gbp)

    expect(donation.reload.amount_minor).to eq(5_000)
    expect(donation.amount_ils_minor).to eq(23_550)
    expect(donation.amount_minor).to be_an(Integer)
    expect(donation.fx_rate_to_ils).to eq(BigDecimal('4.71'))
  end

  it 'exposes the donor full name for the card' do
    donation = build(:donation, donor_first_name: 'Dana', donor_last_name: 'Levi')

    expect(donation.donor_full_name).to eq('Dana Levi')
  end
end
