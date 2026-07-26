# frozen_string_literal: true

# Lookup and conversion across the four supported currencies (D-04).
#
# `exchange_rates.rate_to_ils` is **ILS per one unit of the currency** — USD at
# 3.06 means $1 buys ₪3.06. ILS is the base and sits at exactly 1.
#
# Every rate is a BigDecimal from a `decimal(18,8)` column and every arithmetic
# step stays in BigDecimal until the final round to an Integer minor unit, so no
# amount passes through a Float (see Money).
#
# Rows come from the seeded fallback table and are refreshed in place by
# FetchExchangeRatesJob. A currency with no row is an error, never a silent 1.0 —
# quietly charging a donor at par would be worse than failing.
class ExchangeRateService
  class MissingRateError < StandardError; end

  ONE = BigDecimal(1)

  # Rates are read once per instance. Build one and reuse it across a request;
  # the class-level shortcuts below build a throwaway for one-off callers.
  def initialize(rates: nil)
    @rates = rates&.transform_keys { |c| Money.normalize_currency(c) }
             &.transform_values { |r| Money.to_decimal(r) }
  end

  class << self
    def rate_to_ils(currency) = new.rate_to_ils(currency)
    def convert(money, to:) = new.convert(money, to: to)
    def to_ils(money) = new.to_ils(money)
    def rates = new.rates
  end

  # BigDecimal ILS per one major unit of `currency`.
  def rate_to_ils(currency)
    code = Money.normalize_currency(currency)
    return ONE if code == CurrencyEnum::BASE_CURRENCY

    rates.fetch(code) do
      raise MissingRateError, "no exchange rate on file for #{code}"
    end
  end

  # `pluck(:currency)` casts through the enum and hands back the lowercase key
  # ("ils") while the column holds "ILS" — normalising both ends sidesteps it.
  def rates
    @rates ||= ExchangeRate.pluck(:currency, :rate_to_ils).to_h do |currency, rate|
      [ Money.normalize_currency(currency), Money.to_decimal(rate) ]
    end
  end

  def to_ils(money) = convert(money, to: CurrencyEnum::BASE_CURRENCY)

  # Converts through ILS: the source amount is valued in ILS, then divided by the
  # target's rate. Same-currency conversion is the identity and does not touch
  # the rate table at all, so an ILS-only app still works with an empty table.
  def convert(money, to:)
    target = Money.normalize_currency(to)
    return money if money.currency == target

    ils = BigDecimal(money.amount_minor) * rate_to_ils(money.currency)
    minor = ils / rate_to_ils(target)

    Money.from_minor(Money.round_to_integer(minor), target)
  end
end
