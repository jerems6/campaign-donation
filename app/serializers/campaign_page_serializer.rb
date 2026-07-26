# frozen_string_literal: true

# The whole prop payload for /:locale/:currency/campaigns/:slug — the one thing
# `CampaignsController#show` renders.
#
# Composing the page here rather than in the controller keeps the four parts
# independently readable and independently testable, and gives the request specs
# a single object whose output *is* the contract.
#
# `locale` and `currency` are echoed back at the top level because the page needs
# them for the nav control and the form defaults (D-05, D-06). `currency` is the
# viewer's preference and reaches exactly two places: the tier amounts, and this
# echo. It never reaches a donation card (D-04).
class CampaignPageSerializer
  attr_reader :campaign, :locale, :currency, :page, :per_page, :exchange_rates

  def initialize(campaign:, locale:, currency:, page: 1, per_page: 10, exchange_rates: ExchangeRateService.new)
    @campaign = campaign
    @locale = locale
    @currency = currency
    @page = page
    @per_page = per_page
    @exchange_rates = exchange_rates
  end

  def to_h
    {
      locale: locale,
      currency: currency,
      campaign: CampaignSerializer.new(campaign, locale: locale).to_h,
      progress: ProgressSerializer.new(campaign, locale: locale).to_h,
      amountTiers: amount_tiers,
      donations: DonationFeedSerializer.new(campaign, locale: locale, page: page, per_page: per_page).to_h
    }
  end

  private

  def amount_tiers
    campaign.amount_tiers.map do |tier|
      AmountTierSerializer.new(tier, locale: locale, currency: currency, exchange_rates: exchange_rates).to_h
    end
  end
end
