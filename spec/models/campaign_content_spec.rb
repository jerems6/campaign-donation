# frozen_string_literal: true

require 'rails_helper'

RSpec.describe CampaignContent do
  subject(:content) { create(:campaign_content) }

  it 'has a valid factory in both locales' do
    expect(build(:campaign_content, :english)).to be_valid
    expect(build(:campaign_content, :hebrew)).to be_valid
  end

  describe 'associations' do
    it { is_expected.to belong_to(:campaign) }
    it { is_expected.to have_rich_text(:body) }
    it { is_expected.to have_many_attached(:cover_images) }
  end

  describe 'enums' do
    it {
      is_expected.to define_enum_for(:locale)
        .with_values(en: 'en', he: 'he')
        .backed_by_column_of_type(:string)
    }
  end

  describe 'validations' do
    it { is_expected.to validate_presence_of(:title) }

    it 'requires a rich body' do
      expect(build(:campaign_content, body: '')).to be_invalid
    end

    it 'rejects an unknown locale' do
      expect(build(:campaign_content, locale: 'fr')).to be_invalid
    end

    it 'allows one content per locale per campaign' do
      campaign = create(:campaign)
      create(:campaign_content, campaign: campaign, locale: :en)

      expect(build(:campaign_content, campaign: campaign, locale: :en)).to be_invalid
      expect(build(:campaign_content, campaign: campaign, locale: :he)).to be_valid
    end

    it 'lets a different campaign reuse the same locale' do
      create(:campaign_content, locale: :en)

      expect(build(:campaign_content, campaign: create(:campaign), locale: :en)).to be_valid
    end

    it 'accepts a blank video_url but not a malformed one' do
      expect(build(:campaign_content, video_url: nil)).to be_valid
      expect(build(:campaign_content, video_url: 'youtube.com/watch')).to be_invalid
      expect(build(:campaign_content, video_url: 'https://www.youtube.com/watch?v=x')).to be_valid
    end
  end

  describe 'rich text and attachments' do
    it 'stores the authored markup, not plain text' do
      expect(content.body.to_s).to include('<h1>A garden where the desert used to be</h1>')
    end

    it 'carries its own cover images' do
      with_images = create(:campaign_content, :with_cover_images)

      expect(with_images.cover_images).to be_attached
      expect(with_images.cover_images.count)
        .to eq(Rails.root.glob('db/seeds/images/orange-garden-cover-*.jpg').count)
    end
  end
end
