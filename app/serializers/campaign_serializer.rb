# frozen_string_literal: true

# The campaign itself, written in the requested locale (D-05).
#
# Bodies are authored per locale as separate rich texts, never machine
# translated, so this picks the matching `CampaignContent` and renders **that**
# body. The rich text is rendered to HTML here rather than in the browser: it is
# Action Text's own sanitised output, which is the only rendering of it anyone
# should trust, and doing it on the server keeps Trix out of the client bundle
# entirely (there is no authoring UI — campaigns come from `db/seeds.rb`, D-10).
#
# `contentLocale` is reported alongside the requested locale because they can
# differ: a campaign that has not been written in the requested language falls
# back to the default one rather than showing an empty page, and the front end
# is entitled to know that happened.
class CampaignSerializer
  attr_reader :campaign, :locale

  def initialize(campaign, locale:)
    @campaign = campaign
    @locale = locale
  end

  def to_h
    {
      slug: campaign.slug,
      accentColor: campaign.accent_color,
      contentLocale: content.locale,
      title: content.title,
      subtitle: content.subtitle,
      body: content.body.to_s,
      videoUrl: content.video_url,
      coverImages: cover_images
    }
  end

  private

  def content
    @content ||= campaign.content_for(locale) ||
                 campaign.content_for(I18n.default_locale) ||
                 raise(ActiveRecord::RecordNotFound, "campaign #{campaign.slug} has no content in any locale")
  end

  # Path, not URL: the front end is served from the same origin, so a host here
  # would only be one more thing to configure wrongly per environment.
  def cover_images
    content.cover_images.map do |image|
      {
        id: image.id,
        url: Rails.application.routes.url_helpers.rails_blob_path(image, only_path: true),
        filename: image.filename.to_s,
        contentType: image.content_type
      }
    end
  end
end
