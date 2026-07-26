# frozen_string_literal: true

require 'rails_helper'

# D-10: seeds are the only way a campaign is authored, and they must be
# re-runnable. Phase 1 is done when `db:seed` twice leaves exactly one fully
# populated campaign.
RSpec.describe 'db/seeds.rb', type: :model do
  subject(:campaign) { Campaign.find_by(slug: 'orange-garden') }

  def seed! = Rails.application.load_seed

  context 'after one run' do
    before { seed! }

    it 'creates the Orange Garden campaign with its ₪5,000,000 goal' do
      expect(Campaign.count).to eq(1)
      expect(campaign.goal_ils_minor).to eq(500_000_000)
      expect(campaign.accent_color).to eq('#F5811F')
    end

    it 'authors both locales with title, subtitle, rich body and video' do
      expect(campaign.campaign_contents.pluck(:locale)).to match_array(%w[en he])

      campaign.campaign_contents.each do |content|
        expect(content.title).to be_present
        expect(content.subtitle).to be_present
        expect(content.video_url).to start_with('https://')
        expect(content.body).to be_present
      end

      expect(campaign.content_for(:en).title).to eq('The Orange Garden')
      expect(campaign.content_for(:he).title).to eq('הגן הכתום')
    end

    # Asserted structurally rather than by wording: the copy is the maintainer's
    # to edit, but it has to stay rich text with the elements Phase 5 styles.
    it 'authors a substantial rich body with headings and images in both locales' do
      campaign.campaign_contents.each do |content|
        html = content.body.to_s

        expect(html).to match(/<h[1-6][\s>]/)
        expect(html).to match(/<img[\s>]|<action-text-attachment[\s>]/)
        expect(content.body.to_plain_text.length).to be > 500
      end
    end

    it 'attaches every seed image to both locales' do
      seed_images = Rails.root.glob('db/seeds/images/*.jpg').map { |path| path.basename.to_s }

      expect(seed_images).not_to be_empty
      campaign.campaign_contents.each do |content|
        expect(content.cover_images).to be_attached
        expect(content.cover_images.map { |image| image.filename.to_s }).to match_array(seed_images)
      end
    end

    it 'creates the five amount tiers in order, with both labels (D-10)' do
      tiers = campaign.amount_tiers.ordered

      expect(tiers.map(&:amount_ils_minor))
        .to eq([18_000, 26_000, 36_000, 180_000, 500_000])
      expect(tiers.map(&:position)).to eq([0, 1, 2, 3, 4])
      expect(tiers.map(&:label_en)).to all(be_present)
      expect(tiers.map(&:label_he)).to all(be_present)
      expect(tiers.first.label_en).to eq('Plant a Tree of Life')
    end

    it 'seeds the four fallback exchange rates with ILS as the base (D-04)' do
      # pluck casts through the enum, so it yields the labels; the column itself
      # holds the ISO codes.
      expect(ExchangeRate.pluck(:currency)).to match_array(%w[ils usd cad gbp])
      expect(ExchangeRate.lease_connection.select_values('SELECT currency FROM exchange_rates'))
        .to match_array(%w[ILS USD CAD GBP])
      expect(ExchangeRate.find_by(currency: 'ILS').rate_to_ils).to eq(1)
    end
  end

  context 'when run twice' do
    before { 2.times { seed! } }

    it 'leaves exactly one fully populated campaign' do
      expect(Campaign.count).to eq(1)
      expect(CampaignContent.count).to eq(2)
      expect(AmountTier.count).to eq(5)
      expect(ExchangeRate.count).to eq(4)
    end

    it 'does not duplicate cover images or their blobs' do
      english = campaign.content_for(:en).cover_images
      hebrew = campaign.content_for(:he).cover_images
      seed_image_count = Rails.root.glob('db/seeds/images/*.jpg').count

      expect(english.count).to eq(seed_image_count)
      expect(hebrew.count).to eq(seed_image_count)
      # Both locales share one blob per file — no blob is uploaded twice.
      expect(hebrew.blobs.map(&:id)).to match_array(english.blobs.map(&:id))
      expect(ActiveStorage::Blob.count).to eq(seed_image_count)
    end

    # An image file swapped for a new one has to reach the app; matching on
    # filename alone would go on serving the old bytes for ever.
    it 'replaces a cover blob whose image file no longer matches' do
      stale = campaign.content_for(:en).cover_images.blobs.first
      stale.update!(checksum: 'not-the-checksum-of-the-file-on-disk')

      seed!

      expect(ActiveStorage::Blob.where(id: stale.id)).to be_empty
      expect(campaign.content_for(:en).cover_images.count)
        .to eq(Rails.root.glob('db/seeds/images/*.jpg').count)
    end

    it 'keeps one rich text per locale' do
      expect(ActionText::RichText.where(record_type: 'CampaignContent').count).to eq(2)
    end

    it 'does not push a refreshed exchange rate back to its fallback' do
      ExchangeRate.find_by(currency: 'USD').update!(rate_to_ils: 9.99)

      seed!

      expect(ExchangeRate.find_by(currency: 'USD').rate_to_ils).to eq(BigDecimal('9.99'))
    end
  end
end
