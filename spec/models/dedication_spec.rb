# frozen_string_literal: true

require 'rails_helper'

RSpec.describe Dedication do
  subject(:dedication) { create(:dedication) }

  it 'has a valid factory for both types' do
    expect(build(:dedication)).to be_valid
    expect(build(:dedication, :memory)).to be_valid
  end

  describe 'associations' do
    it { is_expected.to belong_to(:dedicatable) }

    it 'hangs off a one-time donation or off a recurring plan' do
      expect(create(:dedication).dedicatable).to be_a(Donation)
      expect(create(:dedication, :for_recurring_plan).dedicatable).to be_a(RecurringPlan)
    end

    it 'rejects any other owner type' do
      expect(build(:dedication, dedicatable: create(:campaign))).to be_invalid
    end

    it 'is destroyed with its owner' do
      donation = create(:donation, :with_dedication)

      expect { donation.destroy }.to change(described_class, :count).by(-1)
    end
  end

  describe 'enums' do
    it {
      is_expected.to define_enum_for(:dedication_type)
        .with_values(honor: 'honor', memory: 'memory')
        .backed_by_column_of_type(:string)
    }

    it 'rejects an unknown dedication type' do
      expect(build(:dedication, dedication_type: 'birthday')).to be_invalid
    end
  end

  describe 'validations' do
    it { is_expected.to validate_presence_of(:dedicatee_name) }
    it { is_expected.to validate_presence_of(:recipient_email) }

    it 'requires a well-formed recipient email' do
      expect(build(:dedication, recipient_email: 'not-an-email')).to be_invalid
      expect(build(:dedication, recipient_email: 'family@example.com')).to be_valid
    end

    it 'leaves the personal message optional' do
      expect(build(:dedication, personal_message: nil)).to be_valid
    end
  end

  # D-06: the form renders Recipient's Name only for a memory dedication, so an
  # honour dedication must never carry one.
  describe 'recipient_name' do
    it 'is optional on a memory dedication' do
      expect(build(:dedication, :memory, recipient_name: 'Yosef Levi')).to be_valid
      expect(build(:dedication, :memory, recipient_name: nil)).to be_valid
    end

    it 'is rejected on an honour dedication' do
      dedication = build(:dedication, dedication_type: :honor, recipient_name: 'Yosef Levi')

      expect(dedication).to be_invalid
      expect(dedication.errors[:recipient_name]).to be_present
    end

    it 'treats a blank submitted value on an honour dedication as absent' do
      dedication = build(:dedication, dedication_type: :honor, recipient_name: '   ')

      expect(dedication).to be_valid
      expect(dedication.recipient_name).to be_nil
    end

    it 'is dropped when a memory dedication is changed to an honour one' do
      dedication = create(:dedication, :memory)
      dedication.dedication_type = :honor

      expect(dedication).to be_invalid
    end
  end

  it 'normalises the recipient email' do
    dedication = create(:dedication, recipient_email: ' Family@Example.COM ')

    expect(dedication.recipient_email).to eq('family@example.com')
  end

  it 'allows only one dedication per owner' do
    donation = create(:donation, :with_dedication)

    expect { create(:dedication, dedicatable: donation) }
      .to raise_error(ActiveRecord::RecordNotUnique)
  end
end
