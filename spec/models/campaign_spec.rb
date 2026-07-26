# frozen_string_literal: true

require 'rails_helper'

RSpec.describe Campaign do
  subject(:campaign) { create(:campaign) }

  it 'has a valid factory' do
    expect(build(:campaign)).to be_valid
  end

  describe 'associations' do
    it { is_expected.to have_many(:campaign_contents).dependent(:destroy) }
    it { is_expected.to have_many(:amount_tiers).dependent(:destroy) }
    it { is_expected.to have_many(:recurring_plans).dependent(:destroy) }
    it { is_expected.to have_many(:donations).dependent(:destroy) }
  end

  describe 'validations' do
    it { is_expected.to validate_presence_of(:slug) }
    it { is_expected.to validate_presence_of(:accent_color) }

    it 'requires a unique slug' do
      create(:campaign, slug: 'orange-garden')

      expect(build(:campaign, slug: 'orange-garden')).to be_invalid
      expect(build(:campaign, slug: 'orange-garden-two')).to be_valid
    end

    it 'accepts a lowercase dashed slug' do
      expect(build(:campaign, slug: 'orange-garden')).to be_valid
    end

    it 'rejects a slug with spaces or capitals' do
      expect(build(:campaign, slug: 'Orange Garden')).to be_invalid
    end

    it 'requires a positive integer goal in minor units' do
      expect(build(:campaign, goal_ils_minor: 0)).to be_invalid
      expect(build(:campaign, goal_ils_minor: -1)).to be_invalid
      expect(build(:campaign, goal_ils_minor: 500_000_000)).to be_valid
    end

    it 'requires accent_color to be a hex colour (D-11)' do
      expect(build(:campaign, accent_color: '#F5811F')).to be_valid
      expect(build(:campaign, accent_color: '#FFF')).to be_valid
      expect(build(:campaign, accent_color: 'orange')).to be_invalid
    end
  end

  describe '#amount_tiers' do
    it 'reads back in position order regardless of insertion order' do
      third = create(:amount_tier, campaign: campaign, position: 2)
      first = create(:amount_tier, campaign: campaign, position: 0)
      second = create(:amount_tier, campaign: campaign, position: 1)

      expect(campaign.reload.amount_tiers).to eq([first, second, third])
    end
  end

  describe '#content_for' do
    let(:campaign) { create(:campaign, :with_contents) }

    it 'finds the content for a locale given as a symbol or a string' do
      expect(campaign.content_for(:he).title).to eq('הגן הכתום')
      expect(campaign.content_for('en').title).to eq('The Orange Garden')
    end

    it 'returns nil for a locale that has no content' do
      expect(campaign.content_for(:fr)).to be_nil
    end
  end

  describe '#to_param' do
    it 'is the slug, so routes read /campaigns/orange-garden (D-05)' do
      expect(build(:campaign, slug: 'orange-garden').to_param).to eq('orange-garden')
    end
  end
end
