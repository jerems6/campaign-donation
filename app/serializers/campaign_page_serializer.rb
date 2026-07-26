# frozen_string_literal: true

# The whole prop payload for /:locale/:currency/campaigns/:slug — the one thing
# `CampaignsController#show` renders.
#
# Composing the page here rather than in the controller keeps the four parts
# independently readable and independently testable, and gives the request specs
# a single object whose output *is* the contract.
#
# **The four expensive props are lambdas, and that is the point.**
# `InertiaRails::PropsResolver` calls a prop only if the request actually asks
# for it, so a partial reload — `X-Inertia-Partial-Data: donations`, which is
# exactly what "Show more" sends — pays for the donation query alone. Building
# them eagerly would mean every "Show more" also re-rendered the Action Text
# body, re-ran the two progress aggregates and re-priced every amount tier
# through the rate table, to throw all of it away before the response was
# written.
#
# The resolved payload is identical either way: a lambda changes *when* a prop
# is built, never what it contains. `have_exact_props` in
# spec/requests/campaign_show_spec.rb asserts that, unchanged from before the
# props were made lazy.
#
# `locale` and `currency` stay plain values — they are two strings already in
# hand, and wrapping them would buy nothing. Both are echoed back because the
# page needs them for the nav control and the form defaults (D-05, D-06).
# `currency` is the viewer's preference and reaches exactly two places: the tier
# amounts, and this echo. It never reaches a donation card (D-04).
#
# `availableLocales` and `availableCurrencies` are plain for the same reason and
# then some: they are two frozen constants, and a lambda around a frozen array
# would cost an allocation and an `instance_exec` to hand back something already
# in memory while implying an expense that is not there. They come from
# `LocalisedUrl` rather than from the model enums directly because that concern
# is the definition of what a URL segment may be, and the nav's whole job is to
# build `/:locale/:currency/` URLs the router will not redirect away from (D-13).
class CampaignPageSerializer
  attr_reader :campaign, :locale, :currency, :page, :per_page, :exchange_rates, :donation_step

  def initialize(campaign:, locale:, currency:, page: 1, per_page: 10,
                 exchange_rates: ExchangeRateService.new, donation_step: nil)
    @campaign = campaign
    @locale = locale
    @currency = currency
    @page = page
    @per_page = per_page
    @exchange_rates = exchange_rates
    @donation_step = donation_step
  end

  # A Hash, as before — but four of its six values are callables Inertia
  # resolves on demand rather than finished hashes.
  #
  # Each lambda goes through `serializer`, a captured reference to this object,
  # rather than calling its own methods directly. That is not a style choice:
  # `InertiaRails::PropEvaluator` resolves a Proc with
  # `controller.instance_exec(&prop)`, so inside these blocks `self` is the
  # **controller**, not this object. A bare `-> { amount_tiers }` raises
  # NameError on CampaignsController. Captured locals survive `instance_exec`;
  # the receiver does not.
  #
  # `donations` is the one prop that is not a bare lambda. It is an
  # `InertiaRails.merge` prop appending at `items` and matched on `id`, which is
  # what turns "Show more" into an append instead of a replace: the client
  # concatenates the incoming `donations.items` onto the ones already rendered,
  # replaces everything else in the feed (`page`, `totalCount`, `nextPage`) with
  # the fresh values, and — because of `match_on` — replaces a row it has already
  # seen in place rather than rendering it twice. That last part is the duplicate
  # half of D-13's offset-pagination shift, handled by the transport rather than
  # by a computed on the page.
  #
  # A MergeProp is still resolved on demand, so this changes nothing about the
  # laziness above: a partial reload of `donations` builds the feed and nothing
  # else, and a partial reload of anything else does not build the feed.
  def to_h
    serializer = self

    {
      locale: locale,
      currency: currency,
      availableLocales: LocalisedUrl::LOCALES,
      availableCurrencies: LocalisedUrl::CURRENCIES,
      # Which step of the donation modal is open, or nil for none (D-06). A
      # plain value, and the cheapest prop on the page: it is the `:step` route
      # segment echoed back, so the client's step navigation is a partial reload
      # of this one string and nothing else is rebuilt behind the overlay.
      donationStep: donation_step,
      campaign: -> { serializer.campaign_props },
      progress: -> { serializer.progress_props },
      amountTiers: -> { serializer.amount_tier_props },
      donations: InertiaRails.merge(append: { items: :id }) { serializer.donation_feed_props }
    }
  end

  # The four below are public because the lambdas above call them from the
  # controller's context, where `send` on a private method would be the only
  # alternative and would hide the reason.

  def campaign_props
    CampaignSerializer.new(campaign, locale: locale).to_h
  end

  def progress_props
    ProgressSerializer.new(campaign, locale: locale).to_h
  end

  def amount_tier_props
    campaign.amount_tiers.map do |tier|
      AmountTierSerializer.new(tier, locale: locale, currency: currency, exchange_rates: exchange_rates).to_h
    end
  end

  def donation_feed_props
    DonationFeedSerializer.new(campaign, locale: locale, page: page, per_page: per_page).to_h
  end
end
