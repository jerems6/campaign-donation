# frozen_string_literal: true

# The one place a donor-typed amount becomes money.
#
# The donation form's "Other" field is free text, and a tier button submits a
# string too (D-06) — so every amount this app ever charges arrives as a String
# and has to be turned into an integer count of minor units. That conversion is
# the single most dangerous line in the write side, because the obvious way to
# write it is `amount.to_f * 100`, and `Money` will not let you: `from_major`
# raises on a Float rather than rounding one, and there is deliberately no
# `#to_f` anywhere in the money layer.
#
# **This parser never produces a Float either.** It is a regular expression and
# integer arithmetic: split on the decimal point, pad the fractional part to the
# currency's exponent, and add. No `to_f`, no `BigDecimal`, no rounding — because
# rounding is exactly the behaviour that must not happen here. `"180.005"` is not
# ₪180.01 and it is not ₪180; it is an amount this app cannot charge, and the
# donor is told so.
#
# What is accepted, and why each rejection is a rejection:
#
#   "180"      => 18_000   digits only
#   "180.5"    => 18_050   one decimal place, padded
#   "180.50"   => 18_050
#   " 180 "    => 18_000   surrounding whitespace is a paste artefact, not intent
#   "180.005"  => rejected three decimal places is more precision than the currency
#                          has; silently rounding it is how money gets corrupted
#   "1,800"    => rejected a comma is a thousands separator in en and a decimal
#                          separator in much of the world. This app serves two
#                          locales and four currencies and has no basis for
#                          guessing which one this donor meant, so it asks again
#   "180."     => rejected a trailing point is a half-typed number
#   "-180"     => rejected you cannot donate a negative amount
#   "0"        => rejected nor a zero one
#   "1e3"      => rejected scientific notation is not a thing donors type; it is
#                          a thing `to_f` accepts, which is the point
#   ""/nil     => rejected
#
# The failure is a reason, not a boolean, so the form can say which of those
# happened. The messages live in config/locales/*.yml under `donations.errors`.
module AmountInput
  # Anything above this is a typo or an attack, not a donation, and the columns
  # are `bigint` — a hundred million major units leaves four orders of magnitude
  # of headroom below the signed 64-bit ceiling.
  MAX_MAJOR_UNITS = 100_000_000

  REASONS = %i[blank malformed not_positive too_large].freeze

  Result = Struct.new(:money, :reason, keyword_init: true) do
    def valid? = reason.nil?
    def amount_minor = money&.amount_minor
  end

  class << self
    # Returns a Result carrying either a Money or the reason it could not build
    # one. Raises only for an unsupported currency, which cannot come from a
    # request — the route constraints and `LocalisedUrl` settle the currency
    # before anything reaches here (D-04, D-05).
    def parse(raw, currency)
      return failure(:blank) if raw.nil?

      text = normalise(raw)
      # A type this cannot represent exactly — a Float above all — is malformed,
      # not missing: something was supplied, and it is not an amount.
      return failure(:malformed) if text.nil?
      return failure(:blank) if text.empty?
      return failure(:malformed) unless pattern(currency).match?(text)

      minor = to_minor(text, currency)
      return failure(:not_positive) unless minor.positive?
      return failure(:too_large) if minor > MAX_MAJOR_UNITS * Money.subunit_factor(currency)

      Result.new(money: Money.from_minor(minor, currency))
    end

    private

    # An Integer is accepted because it is already exact — a spec or a seed may
    # hand one over. A Float is not, for the same reason `Money.from_major`
    # refuses one: by the time it reaches here it may already be wrong.
    def normalise(raw)
      case raw
      when String  then raw.strip
      when Integer then raw.to_s
      end
    end

    # Built from the currency rather than hard-coded to two decimal places, so a
    # currency with a different exponent would be a table entry in `Money` and
    # not a second regular expression to keep in step.
    def pattern(currency)
      /\A\d+(?:\.\d{1,#{exponent(currency)}})?\z/
    end

    def to_minor(text, currency)
      units, subunits = text.split(".", 2)

      units.to_i * Money.subunit_factor(currency) +
        subunits.to_s.ljust(exponent(currency), "0").to_i
    end

    # 100 => 2. Integer only — `Math.log10` returns a Float, and this file does
    # not produce Floats.
    def exponent(currency)
      factor = Money.subunit_factor(currency)
      zeros = factor.to_s.count("0")

      unless 10**zeros == factor
        raise ArgumentError, "#{currency} has a subunit factor of #{factor}, which is not a power of ten"
      end

      zeros
    end

    def failure(reason) = Result.new(reason: reason)
  end
end
