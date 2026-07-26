# frozen_string_literal: true

require 'rails_helper'

RSpec.describe RecurringPlan do
  subject(:plan) { create(:recurring_plan) }

  it 'has a valid factory' do
    expect(build(:recurring_plan)).to be_valid
  end

  describe 'associations' do
    it { is_expected.to belong_to(:campaign) }
    it { is_expected.to have_many(:donations).dependent(:destroy) }
    it { is_expected.to have_one(:dedication).dependent(:destroy) }

    it 'holds its dedication polymorphically' do
      plan = create(:recurring_plan, :with_dedication)

      expect(plan.dedication.dedicatable).to eq(plan)
      expect(plan.dedication.dedicatable_type).to eq('RecurringPlan')
    end
  end

  describe 'enums' do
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
  end

  describe 'validations' do
    it 'accepts 2 to 36 months and nothing outside it (D-00, D-06)' do
      expect(build(:recurring_plan, months: 1)).to be_invalid
      expect(build(:recurring_plan, months: 2)).to be_valid
      expect(build(:recurring_plan, months: 36)).to be_valid
      expect(build(:recurring_plan, months: 37)).to be_invalid
    end

    it 'requires a positive integer amount in minor units' do
      expect(build(:recurring_plan, amount_minor: 0)).to be_invalid
      expect(build(:recurring_plan, amount_minor: 18_000)).to be_valid
    end

    it 'requires the donor details captured on step 2 (D-06)' do
      expect(build(:recurring_plan, donor_email: nil)).to be_invalid
      expect(build(:recurring_plan, donor_email: 'not-an-email')).to be_invalid
      expect(build(:recurring_plan, donor_first_name: nil)).to be_invalid
      expect(build(:recurring_plan, donor_last_name: nil)).to be_invalid
      expect(build(:recurring_plan, donor_phone: nil)).to be_invalid
    end

    it 'requires the receipt name and ID only when the donor asked for them' do
      expect(build(:recurring_plan, donor_receipt_name_differs: true)).to be_invalid
      expect(build(:recurring_plan, :different_receipt_name)).to be_valid
    end
  end

  describe '#total_amount_minor' do
    it 'is the monthly amount times the number of months' do
      expect(build(:recurring_plan, amount_minor: 18_000, months: 36).total_amount_minor)
        .to eq(648_000)
    end

    it 'is nil while the form has not supplied both parts' do
      expect(described_class.new.total_amount_minor).to be_nil
    end
  end

  it 'normalises the donor email' do
    plan = create(:recurring_plan, donor_email: '  Dana@Example.COM ')

    expect(plan.donor_email).to eq('dana@example.com')
  end
end
