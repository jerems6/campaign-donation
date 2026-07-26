# frozen_string_literal: true

require "rails_helper"

# The URL shape itself (D-05): what the canonical route accepts, and what every
# near-miss is redirected to.
#
# All of these are 302s, not 301s. They are corrections and defaults, not
# permanent canonical mappings — the default campaign, the default locale and
# the set of priceable currencies can all change, and a 301 cached in a
# visitor's browser would outlive the change.
RSpec.describe "Campaign routing" do
  let!(:campaign) { create(:campaign, slug: "orange-garden") }

  before { create(:campaign_content, :english, campaign: campaign) }

  describe "the root path" do
    it "redirects to the seeded campaign at the default locale and currency" do
      get "/"

      expect(response).to redirect_to("/en/ils/campaigns/orange-garden")
      expect(response).to have_http_status(:found)
    end

    it "lands on a page that renders, rather than merely on a URL" do
      get "/"
      follow_redirect!

      expect(response).to have_http_status(:ok)
      expect(inertia).to render_component("Campaigns/Show")
    end

    it "404s only when nothing has been seeded at all" do
      Campaign.destroy_all

      get "/"

      expect(response).to have_http_status(:not_found)
    end
  end

  describe "a missing segment" do
    it "supplies both when neither is given" do
      get "/campaigns/orange-garden"

      expect(response).to redirect_to("/en/ils/campaigns/orange-garden")
    end

    it "supplies the currency when only the locale is given" do
      get "/he/campaigns/orange-garden"

      expect(response).to redirect_to("/he/ils/campaigns/orange-garden")
    end
  end

  describe "an unrecognised segment" do
    it "replaces an unsupported locale with the default, keeping the currency" do
      get "/fr/gbp/campaigns/orange-garden"

      expect(response).to redirect_to("/en/gbp/campaigns/orange-garden")
    end

    it "replaces an unsupported currency with ILS, keeping the locale" do
      get "/he/eur/campaigns/orange-garden"

      expect(response).to redirect_to("/he/ils/campaigns/orange-garden")
    end

    it "replaces both when both are unsupported" do
      get "/fr/eur/campaigns/orange-garden"

      expect(response).to redirect_to("/en/ils/campaigns/orange-garden")
    end

    it "normalises upper-case segments rather than rejecting them" do
      get "/EN/ILS/campaigns/orange-garden"

      expect(response).to redirect_to("/en/ils/campaigns/orange-garden")
    end

    it "still redirects when the slug names no campaign, so the 404 comes from the canonical URL" do
      get "/fr/eur/campaigns/no-such-campaign"

      expect(response).to redirect_to("/en/ils/campaigns/no-such-campaign")
      follow_redirect!
      expect(response).to have_http_status(:not_found)
    end
  end

  describe "a currency with no exchange rate on file" do
    it "falls back to ILS rather than failing to price the page" do
      # No USD row exists, so the tier amounts cannot be stated honestly.
      get "/en/usd/campaigns/orange-garden"

      expect(response).to redirect_to("/en/ils/campaigns/orange-garden")
    end

    it "serves ILS itself without consulting the rate table at all" do
      expect(ExchangeRate.count).to eq(0)

      get "/en/ils/campaigns/orange-garden"

      expect(response).to have_http_status(:ok)
    end
  end
end
