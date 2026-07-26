# frozen_string_literal: true

require "rails_helper"

# The prop payload of /:locale/:currency/campaigns/:slug (D-05), asserted whole.
#
# `have_exact_props` rather than `have_props` on purpose: the point of this file
# is the shape of the contract Phase 5 will build against, and a partial matcher
# would let an accidental extra key through — which, given D-07, is exactly the
# class of mistake that matters here.
RSpec.describe "Campaign page" do
  let(:campaign) do
    create(:campaign, slug: "orange-garden", goal_ils_minor: 500_000_000, accent_color: "#F5811F")
  end

  let!(:english) { create(:campaign_content, :english, campaign: campaign) }
  let!(:hebrew)  { create(:campaign_content, :hebrew, campaign: campaign) }

  let!(:tier) do
    create(:amount_tier, campaign: campaign, amount_ils_minor: 18_000, position: 0,
                         label_en: "Plant a Tree of Life", label_he: "נטיעת עץ חיים")
  end

  # The D-04 fallback rates, as db/seeds.rb states them.
  before do
    create(:exchange_rate, currency: :usd, rate_to_ils: 3.72)
    create(:exchange_rate, currency: :cad, rate_to_ils: 2.68)
    create(:exchange_rate, currency: :gbp, rate_to_ils: 4.71)
  end

  it "renders the campaign component" do
    get "/en/ils/campaigns/orange-garden"

    expect(response).to have_http_status(:ok)
    expect(inertia).to render_component("Campaigns/Show")
  end

  it "carries exactly these props in en/ILS" do
    get "/en/ils/campaigns/orange-garden"

    expect(inertia).to have_exact_props(
      # Always present — config.always_include_errors_hash in
      # config/initializers/inertia_rails.rb.
      errors: {},
      locale: "en",
      currency: "ILS",
      campaign: {
        slug: "orange-garden",
        accentColor: "#F5811F",
        contentLocale: "en",
        title: english.title,
        subtitle: english.subtitle,
        # Action Text's rendered, sanitised HTML — not the raw body and not the
        # RichText record's default as_json.
        body: english.body.to_s,
        videoUrl: english.video_url,
        coverImages: []
      },
      progress: {
        raised: { amountMinor: 0, currency: "ILS", formatted: "₪0" },
        goal: { amountMinor: 500_000_000, currency: "ILS", formatted: "₪5,000,000" },
        percent: 0,
        donorCount: 0
      },
      amountTiers: [
        {
          id: tier.id,
          position: 0,
          label: "Plant a Tree of Life",
          amount: { amountMinor: 18_000, currency: "ILS", formatted: "₪180" },
          amountIls: { amountMinor: 18_000, currency: "ILS", formatted: "₪180" }
        }
      ],
      donations: {
        items: [],
        page: 1,
        perPage: 10,
        totalCount: 0,
        totalPages: 0,
        nextPage: nil
      }
    )
  end

  describe "the locale segment" do
    it "renders the Hebrew content, labels and number formatting for he" do
      get "/he/ils/campaigns/orange-garden"

      expect(inertia).to have_props(locale: "he")
      expect(inertia.props[:campaign]).to include(
        "contentLocale" => "he",
        "title" => hebrew.title,
        "subtitle" => hebrew.subtitle,
        "body" => hebrew.body.to_s
      )
      expect(inertia.props[:amountTiers].first["label"]).to eq("נטיעת עץ חיים")
      # he-IL puts the symbol after the amount (D-05).
      expect(inertia.props[:amountTiers].first["amount"]["formatted"]).to eq("180 ₪")
      expect(inertia.props[:progress]["goal"]["formatted"]).to eq("5,000,000 ₪")
    end

    it "falls back to the default locale's content when the requested one is unwritten" do
      hebrew.destroy!

      get "/he/ils/campaigns/orange-garden"

      expect(response).to have_http_status(:ok)
      # The page still answers in Hebrew; only the authored content falls back,
      # and it says so.
      expect(inertia).to have_props(locale: "he")
      expect(inertia.props[:campaign]).to include("contentLocale" => "en", "title" => english.title)
    end

    it "404s a campaign with no content in any locale" do
      english.destroy!
      hebrew.destroy!

      get "/en/ils/campaigns/orange-garden"

      expect(response).to have_http_status(:not_found)
    end
  end

  describe "the currency segment" do
    # ₪180 at 3.72 ILS/$ is $48.39; at 2.68 ILS/C$, C$67.16; at 4.71 ILS/£, £38.22.
    {
      "ils" => { currency: "ILS", amount_minor: 18_000, formatted: "₪180" },
      "usd" => { currency: "USD", amount_minor: 4_839, formatted: "$48.39" },
      "cad" => { currency: "CAD", amount_minor: 6_716, formatted: "C$67.16" },
      "gbp" => { currency: "GBP", amount_minor: 3_822, formatted: "£38.22" }
    }.each do |segment, expected|
      it "prices the amount tiers in #{expected[:currency]} while leaving the ILS figure intact" do
        get "/en/#{segment}/campaigns/orange-garden"

        expect(inertia).to have_props(currency: expected[:currency])
        expect(inertia.props[:amountTiers].first["amount"]).to eq(
          "amountMinor" => expected[:amount_minor],
          "currency" => expected[:currency],
          "formatted" => expected[:formatted]
        )
        # The authored figure never moves, whatever the viewer picked.
        expect(inertia.props[:amountTiers].first["amountIls"]).to eq(
          "amountMinor" => 18_000, "currency" => "ILS", "formatted" => "₪180"
        )
      end
    end

    it "reports progress in ILS whatever the viewer picked (D-04)" do
      create(:donation, :paid, campaign: campaign, amount_minor: 18_000, currency: :ils,
                               fx_rate_to_ils: 1.0, amount_ils_minor: 18_000)

      get "/en/gbp/campaigns/orange-garden"

      expect(inertia.props[:progress]["raised"]).to eq(
        "amountMinor" => 18_000, "currency" => "ILS", "formatted" => "₪180"
      )
      expect(inertia.props[:progress]["goal"]["currency"]).to eq("ILS")
    end

    it "does not restate another donor's donation in the viewer's currency (D-04)" do
      create(:donation, :paid, :in_gbp, campaign: campaign)

      get "/en/usd/campaigns/orange-garden"

      card = inertia.props[:donations]["items"].first
      # Given in GBP, reported in GBP — not in the USD the viewer chose.
      expect(card["amount"]).to eq(
        "amountMinor" => 5_000, "currency" => "GBP", "formatted" => "£50"
      )
      expect(card["amountIls"]).to eq(
        "amountMinor" => 23_550, "currency" => "ILS", "formatted" => "₪235.50"
      )
    end

    it "omits the ILS approximation when the donation was already in ILS (D-04)" do
      create(:donation, :paid, campaign: campaign)

      get "/en/usd/campaigns/orange-garden"

      card = inertia.props[:donations]["items"].first
      expect(card["amount"]["currency"]).to eq("ILS")
      expect(card).not_to have_key("amountIls")
    end
  end

  # The route constraints in config/routes.rb spell the two lists out as
  # literals. This walks the model constants they were copied from, so adding a
  # locale or a currency without touching the route fails here rather than in
  # production.
  describe "every locale × currency the models declare" do
    CampaignContent::LOCALES.each_value do |locale|
      CurrencyEnum::CURRENCIES.each_value do |currency|
        it "serves #{locale}/#{currency.downcase} and echoes both segments back" do
          get "/#{locale}/#{currency.downcase}/campaigns/orange-garden"

          expect(response).to have_http_status(:ok)
          expect(inertia).to render_component("Campaigns/Show")
          expect(inertia).to have_props(locale: locale, currency: currency)
        end
      end
    end
  end

  it "404s a slug that names no campaign" do
    get "/en/ils/campaigns/no-such-campaign"

    expect(response).to have_http_status(:not_found)
  end

  it "serialises attached cover images as same-origin paths" do
    # `identify: false` — the bytes are a stand-in, and letting Active Storage
    # sniff them would make the asserted content type depend on the stand-in.
    english.cover_images.attach(
      io: StringIO.new("not really a jpeg"), filename: "cover.jpg",
      content_type: "image/jpeg", identify: false
    )

    get "/en/ils/campaigns/orange-garden"

    image = inertia.props[:campaign]["coverImages"].first
    expect(image).to include("filename" => "cover.jpg", "contentType" => "image/jpeg")
    expect(image["url"]).to start_with("/rails/active_storage/")
  end
end
