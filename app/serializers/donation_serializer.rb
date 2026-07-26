# frozen_string_literal: true

# One donation card, with D-07's privacy masking applied.
#
# **Masking is absence, not concealment.** A `name_only` donation's payload has
# no `amount` key at all and an `amount_only` donation's has no `donorName`;
# nothing hidden is sent and left for the front end to skip rendering. The
# difference matters — a prop the browser receives is a prop anyone can read in
# the network tab, whatever the template does with it.
#
# Two consequences worth spelling out:
#
#   - `amountIls` is masked with `amount`. It is the same fact in another
#     currency, so hiding one and shipping the other would hide nothing.
#   - `comment` and `createdAt` are present in all three modes (D-07). Only the
#     name and the sum are ever withheld.
#
# The amount is always reported in the currency the donor gave, plus an ILS
# approximation when that was not ILS (D-04) — and never in the viewer's
# favourite currency, which changes the form's defaults and nothing else.
class DonationSerializer
  attr_reader :donation, :locale

  def initialize(donation, locale:)
    @donation = donation
    @locale = locale
  end

  def to_h
    card = {
      id: donation.id,
      createdAt: donation.created_at.utc.iso8601,
      comment: donation.comment
    }

    card[:donorName] = donation.donor_full_name if donation.show_donor_name?
    card.merge!(amounts) if donation.show_amount?
    card
  end

  private

  # The ILS line is omitted when the donation was already in ILS: there is
  # nothing to approximate, and an "≈ ₪180" under a ₪180 card would be noise.
  # It reads the snapshot taken at creation, so a later rate change never
  # restates it (D-04).
  def amounts
    amounts = { amount: money(donation.money) }
    amounts[:amountIls] = money(donation.money_ils) unless base_currency?
    amounts
  end

  def base_currency?
    donation.money&.currency == CurrencyEnum::BASE_CURRENCY
  end

  def money(value) = MoneySerializer.call(value, locale: locale)
end
