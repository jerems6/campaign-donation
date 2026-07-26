# frozen_string_literal: true

# The read side of the campaign page (D-05): one Inertia page at
# /:locale/:currency/campaigns/:slug, plus the two redirects that make sure a
# visitor who arrives at a nearly-right URL still lands on it.
#
# Everything the page renders is assembled by CampaignPageSerializer. In
# particular the D-07 privacy masking happens there, before the payload is
# serialised — a name the donor chose to hide never reaches the browser.
class CampaignsController < InertiaController
  include LocalisedUrl

  # How many donation cards the first render carries; "Show more" asks for the
  # next page (D-00's Recent donations list).
  DONATIONS_PER_PAGE = 10

  before_action :ensure_currency_is_priceable, only: :show

  def show
    render inertia: "Campaigns/Show", props: CampaignPageSerializer.new(
      campaign: campaign,
      locale: current_locale,
      currency: current_currency,
      page: requested_page,
      per_page: DONATIONS_PER_PAGE,
      exchange_rates: exchange_rates,
      donation_step: params[:step]
    ).to_h
  end

  # A campaign URL whose locale/currency segments are missing, mistyped or
  # upper-case. `default_url_options` has already normalised whatever was given,
  # so this just sends the visitor to the canonical form (D-05).
  #
  # The slug is not checked here: if it names nothing, the canonical URL is the
  # honest place for that 404 to happen.
  def resolve
    redirect_to campaign_path(slug: params[:slug]), status: :found
  end

  # The bare hostname. Phase 8 deploys to a domain root, and a 404 there would
  # read as a broken deploy, so it redirects to the seeded campaign at the
  # default locale and currency.
  def default
    redirect_to campaign_path(
      locale: default_locale,
      currency: default_currency.downcase,
      slug: default_campaign.slug
    ), status: :found
  end

  private

  # Everything CampaignSerializer and AmountTierSerializer touch, in one go:
  # `campaign_contents` alone still leaves a query for the rich text, another for
  # the `cover_images` attachments and another for their blobs. Measured, this
  # takes a page with two locales and two cover images from 17 queries to 11, and
  # holds the count flat as cover images are added.
  #
  # **`embeds_attachments` is deliberately not in this list**, which is worth
  # explaining because `with_all_rich_text` — the idiom that preloads it — looks
  # like exactly the fix for a body full of images. It is not, here. Rendering an
  # embed does not go through the `embeds` association at all: Action Text
  # resolves each `<action-text-attachment sgid="…">` through
  # `ActionText::Attachable.from_attachable_sgid`, which is a
  # `GlobalID::Locator.locate_signed` — a fresh `find` per node. Rails has no
  # identity map, so a preloaded blob is not the blob the locator returns.
  # Preloading them therefore costs two extra queries (the embed attachments, and
  # their blobs) and saves none. Verified by counting SQL, not assumed; the
  # measurement is pinned in spec/requests/campaign_show_spec.rb.
  #
  # Both locales are loaded, not just the requested one: there are at most two
  # rows, and loading one means the D-05 fallback to the default locale would
  # cost a second query exactly when the page is already in an unusual state.
  def campaign
    @campaign ||= Campaign
                  .includes(
                    :amount_tiers,
                    campaign_contents: [ :rich_text_body, { cover_images_attachments: :blob } ]
                  )
                  .find_by!(slug: params[:slug])
  end

  # D-10 seeds exactly one campaign, so "the first one" is the seeded one. A
  # database with none at all is an unseeded deploy, not a route to invent a
  # page for.
  def default_campaign
    Campaign.order(:id).first ||
      raise(ActiveRecord::RecordNotFound, "no campaign has been seeded")
  end

  # Read once per request, so every amount on the page is priced at one
  # consistent set of rates (D-04).
  def exchange_rates
    @exchange_rates ||= ExchangeRateService.new
  end

  # The amount tiers are stated in ILS and shown in the requested currency, so a
  # currency with no rate on file cannot be rendered honestly. Rather than 500 or
  # quietly price at par, fall back to ILS — which never needs the rate table.
  def ensure_currency_is_priceable
    exchange_rates.rate_to_ils(current_currency)
  rescue ExchangeRateService::MissingRateError => e
    Rails.logger.warn("[CampaignsController] #{e.message}; falling back to #{default_currency}")
    redirect_to campaign_path(currency: default_currency.downcase, slug: params[:slug]), status: :found
  end

  # Page 1 for anything missing, non-numeric or below the first page. A page
  # past the end is not an error — it is an empty feed.
  def requested_page
    [ params[:page].to_i, 1 ].max
  end
end
