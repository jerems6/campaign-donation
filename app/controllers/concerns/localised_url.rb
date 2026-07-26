# frozen_string_literal: true

# The two URL path segments every page of this app carries: locale and currency
# (D-05). Both are read from `params`, both are normalised, and neither is ever
# trusted as given — the route constraints keep the canonical route clean, and
# the fallback routes hand this concern whatever the visitor actually typed.
#
# The canonical forms differ on purpose: the locale is lower case in both the URL
# and the app (`en`), while the currency is lower case in the URL (`ils`) and the
# ISO code everywhere else (`ILS`), because that is what `Money`, `ExchangeRate`
# and the `currency` enum all speak.
#
# **Currency is a view preference, not a restatement.** It sets what the donor
# will be charged in and what the form defaults to; it never changes how another
# donor's donation is reported (D-04). Nothing here touches a Donation.
module LocalisedUrl
  extend ActiveSupport::Concern

  # Derived from the models rather than restated, so adding a locale or a
  # currency is one edit plus the matching route constraint.
  LOCALES = CampaignContent::LOCALES.values.freeze
  CURRENCIES = CurrencyEnum::CURRENCIES.values.freeze
  CURRENCY_SEGMENTS = CURRENCIES.map(&:downcase).freeze

  included do
    # `around`, not `before`: I18n.locale is thread-local and would otherwise
    # leak out of the request into whatever the thread serves next.
    around_action :with_request_locale
  end

  # Both segments, in the form the URL carries them. Makes every path helper in
  # the controller — and every redirect — carry the current locale and currency
  # without restating them at each call site.
  def default_url_options
    { locale: current_locale, currency: current_currency_segment }
  end

  private

  # "en" / "he".
  def current_locale
    @current_locale ||= normalise_locale(params[:locale])
  end

  # "ILS" / "USD" / "CAD" / "GBP" — the ISO code the rest of the app uses.
  def current_currency
    @current_currency ||= normalise_currency(params[:currency])
  end

  # "ils" / "usd" / "cad" / "gbp" — the form the URL carries.
  def current_currency_segment = current_currency.downcase

  def default_locale = I18n.default_locale.to_s

  def default_currency = CurrencyEnum::BASE_CURRENCY

  # An unrecognised segment falls back to the default rather than 404ing: a
  # visitor who asks for a language or a currency this campaign does not offer
  # still wants to see the campaign.
  def normalise_locale(segment)
    candidate = segment.to_s.downcase
    LOCALES.include?(candidate) ? candidate : default_locale
  end

  def normalise_currency(segment)
    candidate = segment.to_s.downcase
    CURRENCY_SEGMENTS.include?(candidate) ? candidate.upcase : default_currency
  end

  def with_request_locale(&) = I18n.with_locale(current_locale, &)
end
