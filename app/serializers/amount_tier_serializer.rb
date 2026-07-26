# frozen_string_literal: true

# One preset amount button (D-06 step 1), with the label written for the
# requested locale (D-02).
#
# Tiers are authored in ILS, but the button a donor sees has to be in the
# currency they are about to be charged in, so each tier carries both: the
# authored ILS figure and its equivalent in the requested currency. When that
# currency *is* ILS the two are identical and no conversion is performed.
#
# This is the one place the viewer's favourite currency legitimately changes a
# number on the page — it sets the form's defaults (D-04). It does not, and must
# not, restate anybody's donation.
class AmountTierSerializer
  attr_reader :tier, :locale, :currency, :exchange_rates

  def initialize(tier, locale:, currency:, exchange_rates: ExchangeRateService.new)
    @tier = tier
    @locale = locale
    @currency = currency
    @exchange_rates = exchange_rates
  end

  def to_h
    {
      id: tier.id,
      position: tier.position,
      label: tier.label_for(locale),
      amount: money(converted_amount),
      amountIls: money(ils_amount)
    }
  end

  private

  def ils_amount
    Money.from_minor(tier.amount_ils_minor.to_i, CurrencyEnum::BASE_CURRENCY)
  end

  def converted_amount
    exchange_rates.convert(ils_amount, to: currency)
  end

  def money(value) = MoneySerializer.call(value, locale: locale)
end
