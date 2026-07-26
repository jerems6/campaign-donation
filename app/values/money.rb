# frozen_string_literal: true

# An amount of one of the four supported currencies (D-04), held as an integer
# number of minor units — agorot, cents, pence.
#
# **Money never becomes a Float.** Not on the way in, not during arithmetic, not
# during conversion, not during formatting:
#
#   - the amount is an Integer, always;
#   - `from_major` refuses a Float outright rather than silently accepting
#     `0.1 + 0.2`, and takes Integer / String / BigDecimal / Rational instead;
#   - conversion is BigDecimal throughout (see ExchangeRateService);
#   - formatting is integer `divmod` and string work, so no numeric conversion
#     happens there either.
#
# There is deliberately no `#to_f`. If you find yourself wanting one, you want
# `#to_d` (a BigDecimal of the major-unit amount) instead.
class Money
  include Comparable

  # All four currencies divide into 100 minor units, so a minor-unit amount
  # converts to another currency's minor units without a scale adjustment.
  # A currency with a different exponent (JPY, KWD) would need one — hence the
  # explicit table rather than a bare `100`.
  SUBUNIT_FACTOR = { "ILS" => 100, "USD" => 100, "CAD" => 100, "GBP" => 100 }.freeze

  # Half-up: 0.5 agora rounds away from zero, which is what donors and finance
  # people both expect. Banker's rounding would surprise on `.005` boundaries.
  ROUNDING_MODE = BigDecimal::ROUND_HALF_UP

  class UnsupportedCurrencyError < ArgumentError; end
  class IncompatibleCurrencyError < ArgumentError; end

  attr_reader :amount_minor, :currency

  class << self
    # The canonical constructor: an integer count of minor units.
    def from_minor(amount_minor, currency)
      new(amount_minor, currency)
    end

    # Major units — ₪180, £50.25. Accepts anything exact: Integer, String,
    # BigDecimal, Rational. A Float is rejected, because by the time one reaches
    # here the value may already be wrong and no amount of rounding recovers it.
    def from_major(amount, currency)
      if amount.is_a?(Float)
        raise ArgumentError, "Money.from_major will not take a Float (#{amount.inspect}); " \
                             "pass a String, Integer, BigDecimal or Rational"
      end

      decimal = to_decimal(amount)
      new(round_to_integer(decimal * subunit_factor(currency)), currency)
    end

    def zero(currency) = new(0, currency)

    def subunit_factor(currency)
      SUBUNIT_FACTOR.fetch(normalize_currency(currency)) do
        raise UnsupportedCurrencyError, "unsupported currency #{currency.inspect}"
      end
    end

    def normalize_currency(currency)
      currency.to_s.upcase
    end

    # BigDecimal#round returns an Integer when given no scale, and it is the only
    # rounding this class does.
    def round_to_integer(decimal)
      decimal.round(0, ROUNDING_MODE).to_i
    end

    def to_decimal(value)
      case value
      when BigDecimal then value
      when Integer    then BigDecimal(value)
      when Rational   then BigDecimal(value, Float::DIG + 1)
      when String     then BigDecimal(value)
      else raise ArgumentError, "cannot build an exact decimal from #{value.inspect}"
      end
    end
  end

  def initialize(amount_minor, currency)
    unless amount_minor.is_a?(Integer)
      raise ArgumentError, "amount_minor must be an Integer, got #{amount_minor.inspect}"
    end

    @currency = self.class.normalize_currency(currency)
    self.class.subunit_factor(@currency) # raises for an unsupported currency
    @amount_minor = amount_minor
    freeze
  end

  def subunit_factor = self.class.subunit_factor(currency)

  # The major-unit amount as an exact BigDecimal — 18_000 agorot => 180.0.
  def to_d = BigDecimal(amount_minor) / subunit_factor

  def zero? = amount_minor.zero?
  def negative? = amount_minor.negative?
  def positive? = amount_minor.positive?

  def +(other) = self.class.new(amount_minor + compatible(other).amount_minor, currency)
  def -(other) = self.class.new(amount_minor - compatible(other).amount_minor, currency)
  def -@ = self.class.new(-amount_minor, currency)

  # Scaling by a count — 12 installments of ₪180. Integer or exact decimal only,
  # for the same reason `from_major` refuses a Float.
  def *(factor)
    raise ArgumentError, "cannot multiply Money by a Float (#{factor.inspect})" if factor.is_a?(Float)

    self.class.new(self.class.round_to_integer(BigDecimal(amount_minor) * self.class.to_decimal(factor)), currency)
  end

  def ==(other)
    other.is_a?(Money) && other.currency == currency && other.amount_minor == amount_minor
  end
  alias eql? ==

  def hash = [ self.class, currency, amount_minor ].hash

  def <=>(other)
    return nil unless other.is_a?(Money) && other.currency == currency

    amount_minor <=> other.amount_minor
  end

  # Rendered per currency *and* per locale (D-04, D-05):
  #
  #   en: ₪180  $50  C$50  £50        symbol first, CLDR's en pattern
  #   he: 180 ₪  50 $  50 C$  50 £    symbol last, CLDR's he-IL pattern
  #
  # Minor units are shown only when there are any, so a whole amount reads
  # `₪180` rather than `₪180.00`, matching the reference site.
  def format(locale: I18n.locale)
    I18n.with_locale(locale) do
      pattern = I18n.t("money.format", default: "%{unit}%{amount}")
      pattern % { unit: unit, amount: formatted_amount }
    end
  end

  def unit
    I18n.t("money.units.#{currency}", default: currency)
  end

  def to_s = format(locale: :en)

  def inspect = "#<Money #{amount_minor} #{currency}>"

  private

  # Integer maths and string joins only — deliberately not number_to_currency,
  # which would take the amount through Float on the way to a formatted string.
  def formatted_amount
    units, subunits = amount_minor.abs.divmod(subunit_factor)

    digits = delimit(units.to_s)
    digits += I18n.t("money.separator", default: ".") + subunits.to_s.rjust(2, "0") unless subunits.zero?
    negative? ? "-#{digits}" : digits
  end

  def delimit(digits)
    delimiter = I18n.t("money.delimiter", default: ",")
    digits.reverse.scan(/\d{1,3}/).join(delimiter).reverse
  end

  def compatible(other)
    unless other.is_a?(Money) && other.currency == currency
      raise IncompatibleCurrencyError, "cannot combine #{inspect} with #{other.inspect}"
    end

    other
  end
end
