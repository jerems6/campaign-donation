# frozen_string_literal: true

require 'rails_helper'

RSpec.describe AmountTier do
  subject(:tier) { create(:amount_tier) }

  it 'has a valid factory' do
    expect(build(:amount_tier)).to be_valid
  end

  describe 'associations' do
    it { is_expected.to belong_to(:campaign) }
  end

  describe 'validations' do
    it { is_expected.to validate_presence_of(:label_en) }
    it { is_expected.to validate_presence_of(:label_he) }

    it 'requires a positive amount in minor units' do
      expect(build(:amount_tier, amount_ils_minor: 0)).to be_invalid
      expect(build(:amount_tier, amount_ils_minor: 18_000)).to be_valid
    end

    it 'requires a unique position within the campaign' do
      campaign = create(:campaign)
      create(:amount_tier, campaign: campaign, position: 0)

      expect(build(:amount_tier, campaign: campaign, position: 0)).to be_invalid
      expect(build(:amount_tier, campaign: campaign, position: 1)).to be_valid
      expect(build(:amount_tier, campaign: create(:campaign), position: 0)).to be_valid
    end
  end

  describe '.ordered' do
    it 'sorts by position' do
      campaign = create(:campaign)
      second = create(:amount_tier, campaign: campaign, position: 1)
      first = create(:amount_tier, campaign: campaign, position: 0)

      expect(campaign.amount_tiers.ordered).to eq([first, second])
    end
  end

  describe '#label_for' do
    subject(:tier) do
      build(:amount_tier, label_en: 'Plant a Tree of Life', label_he: 'נטיעת עץ חיים')
    end

    it 'returns the Hebrew label for he and the English label otherwise' do
      expect(tier.label_for(:he)).to eq('נטיעת עץ חיים')
      expect(tier.label_for('he')).to eq('נטיעת עץ חיים')
      expect(tier.label_for(:en)).to eq('Plant a Tree of Life')
    end
  end
end
