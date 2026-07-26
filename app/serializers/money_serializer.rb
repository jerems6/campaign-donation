# frozen_string_literal: true

# How every amount reaches the browser: the exact integer, its ISO code, and the
# string to print.
#
# The formatted string is built on the server because formatting is per currency
# *and* per locale (D-04, D-05) and the rules live in the locale files — `₪180`
# in `en`, `180 ₪` in `he`. Shipping the minor units alongside means the front
# end can still compare or sum without ever parsing a formatted string, and
# never has to reimplement Money's rules in JavaScript.
class MoneySerializer
  def self.call(money, locale:)
    return nil if money.nil?

    {
      amountMinor: money.amount_minor,
      currency: money.currency,
      formatted: money.format(locale: locale)
    }
  end
end
