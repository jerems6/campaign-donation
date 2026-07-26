# frozen_string_literal: true

# The fundraising target (D-02). The goal is always ILS (D-04); progress is
# computed from paid donations only (D-03) — Phase 4 owns that read side.
class Campaign < ApplicationRecord
  SLUG_FORMAT = /\A[a-z0-9]+(?:-[a-z0-9]+)*\z/
  HEX_COLOR_FORMAT = /\A#(?:\h{3}|\h{6})\z/

  has_many :campaign_contents, dependent: :destroy
  has_many :amount_tiers, -> { order(:position) },
           inverse_of: :campaign, dependent: :destroy
  has_many :recurring_plans, dependent: :destroy
  has_many :donations, dependent: :destroy

  validates :slug, presence: true, uniqueness: true, format: { with: SLUG_FORMAT }
  validates :goal_ils_minor, numericality: { only_integer: true, greater_than: 0 }
  validates :accent_color, presence: true, format: { with: HEX_COLOR_FORMAT }

  # /:locale/:currency/campaigns/:slug (D-05) — Phase 4 builds the route.
  def to_param = slug

  # `detect`, not `find_by`. `find_by` always issues a query, even when the
  # association is already loaded — so on the campaign page, where the controller
  # preloads `campaign_contents` with their rich text, embeds and cover-image
  # blobs, a `find_by` here would throw all of that away and re-fetch the chain
  # one query at a time. `detect` reads the loaded records; when nothing is
  # loaded it costs one query for at most two rows, which is cheaper than the
  # targeted lookup it replaces anyway.
  def content_for(locale)
    campaign_contents.detect { |content| content.locale == locale.to_s }
  end
end
