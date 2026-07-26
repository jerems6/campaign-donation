# frozen_string_literal: true

# One row per locale (D-02, D-05). Bodies are authored per locale as separate
# rich texts — never machine translation.
class CampaignContent < ApplicationRecord
  LOCALES = { en: "en", he: "he" }.freeze

  belongs_to :campaign

  has_rich_text :body
  has_many_attached :cover_images

  enum :locale, LOCALES, validate: true

  validates :locale, uniqueness: { scope: :campaign_id }
  validates :title, presence: true
  validates :body, presence: true
  validates :video_url, format: { with: %r{\Ahttps?://}, allow_blank: true }
end
