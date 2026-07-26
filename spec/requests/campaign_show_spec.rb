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
      # Shared across every Inertia response (InertiaController), and empty on
      # every request but the one after a successful donate — that redirect
      # lands on a page the new donation is deliberately not on yet (D-03,
      # D-08). It is filtered out of a partial reload along with everything
      # else, which the "Show more" example below still asserts.
      flash: {},
      locale: "en",
      currency: "ILS",
      # The vocabulary the nav's combined EN | ILS control offers (D-13). Codes
      # only — the language names and currency symbols the chips print are
      # presentation. Stated as literals here rather than derived from
      # LocalisedUrl, so that adding a locale or a currency has to be a
      # deliberate edit to the contract and not a silent one.
      availableLocales: %w[en he],
      availableCurrencies: %w[ILS USD CAD GBP],
      # Which step of the donation modal is open (D-06). nil on the campaign
      # URL itself; "amount" or "details" on /donate/:step, which renders this
      # same component with the modal over it.
      donationStep: nil,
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

  # The four expensive props are lambdas, so Inertia builds only what the request
  # asks for. "Show more" is a partial reload of `donations` alone, and it must
  # not pay for the Action Text render, the two progress aggregates or the tier
  # conversions to get one more page of cards.
  describe "a partial reload" do
    before { create(:donation, :paid, campaign: campaign) }

    it "returns only the requested prop" do
      inertia_partial_get("/en/ils/campaigns/orange-garden",
                          only: :donations, component: "Campaigns/Show")

      expect(response).to have_http_status(:ok)
      # `errors` survives everything — it is an AlwaysProp
      # (config.always_include_errors_hash).
      expect(inertia.props.keys).to match_array(%w[errors donations])
      expect(inertia.props[:donations]["totalCount"]).to eq(1)
    end

    it "does not build the props it was not asked for" do
      # Constructing any of these would mean the lambda ran — the whole point of
      # C.1 is that it does not.
      expect(CampaignSerializer).not_to receive(:new)
      expect(ProgressSerializer).not_to receive(:new)
      expect(AmountTierSerializer).not_to receive(:new)

      inertia_partial_get("/en/ils/campaigns/orange-garden",
                          only: :donations, component: "Campaigns/Show")

      expect(response).to have_http_status(:ok)
    end

    it "still paginates, so Show more can ask for the next page" do
      create_list(:donation, CampaignsController::DONATIONS_PER_PAGE, :paid, campaign: campaign)

      inertia_partial_get("/en/ils/campaigns/orange-garden",
                          only: :donations, component: "Campaigns/Show", params: { page: 2 })

      feed = inertia.props[:donations]
      expect(feed["page"]).to eq(2)
      expect(feed["items"].size).to eq(1)
      expect(feed["nextPage"]).to be_nil
    end

    it "builds every prop on a full page load" do
      get "/en/ils/campaigns/orange-garden"

      expect(inertia.props.keys).to match_array(
        %w[errors flash locale currency availableLocales availableCurrencies
           donationStep campaign progress amountTiers donations]
      )
    end
  end

  # "Show more" appends rather than replaces, and that is declared on the
  # payload, not implemented on the page. `append: { items: :id }` puts
  # `donations.items` in `mergeProps` and `donations.items.id` in `matchPropsOn`,
  # which tells Inertia's client to concatenate the incoming cards onto the ones
  # already rendered while replacing a row it has seen before in place — the
  # duplicate half of D-13's offset-pagination shift.
  #
  # It is asserted on the raw page object because these keys are transport
  # metadata, not props: `inertia.props` cannot see them.
  describe "the donations merge prop" do
    it "declares donations.items as an appending merge prop matched on id" do
      inertia_partial_get("/en/ils/campaigns/orange-garden",
                          only: :donations, component: "Campaigns/Show")

      page_object = response.parsed_body
      expect(page_object["mergeProps"]).to eq([ "donations.items" ])
      expect(page_object["matchPropsOn"]).to eq([ "donations.items.id" ])
      # The feed itself is not merged wholesale — page, totalCount and nextPage
      # have to be replaced or "Show more" would never stop offering itself.
      expect(page_object["deepMergeProps"]).to be_nil
    end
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

  # The controller preloads `campaign_contents` with their rich text, the rich
  # text's embeds and the cover-image attachments and blobs. These two guard the
  # preload by the only measure that matters: adding images must not add queries.
  #
  # `Campaign#content_for` is the load-bearing piece and it is easy to break —
  # it uses `detect` rather than `find_by` precisely because `find_by` issues a
  # query even against a loaded association, which silently discards the whole
  # preloaded chain and reintroduces a per-blob lookup.
  describe "the preloaded content chain" do
    def attach_images(content, count)
      count.times do |index|
        content.cover_images.attach(
          io: StringIO.new("image-#{index}"), filename: "cover-#{index}.jpg",
          content_type: "image/jpeg", identify: false
        )
      end
    end

    it "issues no more queries for four cover images than for one" do
      attach_images(english, 1)
      baseline = queries_issued { get "/en/ils/campaigns/orange-garden" }

      attach_images(english, 3)
      grown = queries_issued { get "/en/ils/campaigns/orange-garden" }

      expect(inertia.props[:campaign]["coverImages"].size).to eq(4)
      expect(grown.size).to eq(baseline.size)
    end

    # This one pins a **known limitation**, not a guarantee, and it is written to
    # fail if anyone changes the situation in either direction.
    #
    # An image embedded in a rich body costs exactly one query to render, because
    # Action Text resolves `<action-text-attachment sgid="…">` through
    # `GlobalID::Locator.locate_signed` rather than through the `embeds`
    # association — so no `includes` can flatten it (see CampaignsController#campaign).
    # It matters here because D-10 requires the seeded bodies to hold local
    # attachments, and those bodies carry three images each.
    #
    # If a later phase caches the rendered body — the obvious fix, and the reason
    # D-01 puts Redis behind `config.cache_store` — this example should start
    # failing, and that is the signal to update it.
    it "costs exactly one extra query per image embedded in the body" do
      body_with_embeds = lambda do |count|
        Array.new(count) do |index|
          blob = ActiveStorage::Blob.create_and_upload!(
            io: StringIO.new("embed-#{index}-#{SecureRandom.hex(4)}"),
            filename: "embed-#{index}.jpg", content_type: "image/jpeg", identify: false
          )
          %(<action-text-attachment sgid="#{blob.attachable_sgid}"></action-text-attachment>)
        end.join
      end

      english.update!(body: "<p>One</p>#{body_with_embeds.call(1)}")
      baseline = queries_issued { get "/en/ils/campaigns/orange-garden" }

      english.update!(body: "<p>Three</p>#{body_with_embeds.call(3)}")
      grown = queries_issued { get "/en/ils/campaigns/orange-garden" }

      expect(inertia.props[:campaign]["body"].scan("<figure").size).to eq(3)
      expect(grown.size - baseline.size).to eq(2)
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
