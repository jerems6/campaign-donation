# frozen_string_literal: true

# The progress block: raised, percent funded, donor count, goal.
#
# All four are computed from **paid donations only** (D-03, D-08). A pending or
# failed charge moves nothing, and a 36-month ₪180 commitment adds ₪180 today,
# not ₪6,480 — because the plan's unpaid installments are simply not counted.
#
# Goal and raised are always ILS (D-04); each donation contributes the
# `amount_ils_minor` snapshotted at its creation, so the bar does not shift when
# a rate moves.
class ProgressSerializer
  attr_reader :campaign, :locale

  def initialize(campaign, locale:)
    @campaign = campaign
    @locale = locale
  end

  def to_h
    {
      raised: money(raised),
      goal: money(goal),
      percent: percent,
      donorCount: donor_count
    }
  end

  private

  def paid_donations = campaign.donations.paid

  # Memoised because `to_h` and `percent` both want it, and without this the page
  # runs the same `SUM` twice.
  def raised
    @raised ||= Money.from_minor(paid_donations.sum(:amount_ils_minor).to_i, CurrencyEnum::BASE_CURRENCY)
  end

  def goal
    @goal ||= Money.from_minor(campaign.goal_ils_minor.to_i, CurrencyEnum::BASE_CURRENCY)
  end

  # Integer division, so this rounds **down**: a campaign one agora short of its
  # goal reports 99%, never a 100% it has not reached. Uncapped on purpose — an
  # overfunded campaign says so, and clamping the bar's width is the front end's
  # business, not a reason to misreport the number.
  def percent
    return 0 unless campaign.goal_ils_minor.to_i.positive?

    raised.amount_minor * 100 / campaign.goal_ils_minor
  end

  # Donors, not donations: a recurring donor who has paid twelve months is one
  # donor, and `donor_email` is the only identity the app has (there are no
  # accounts, D-00).
  #
  # The DISTINCT is only as good as the column, and the column is normalised at
  # the model: `DonorDetails` declares
  # `normalizes :donor_email, with: ->(value) { value.strip.downcase }`, so
  # ` Dana@Example.com ` is stored as `dana@example.com` and counts as the same
  # donor as a later lower-case submission. That matters because Phase 6 submits
  # this field as free text — the normalisation is load-bearing here, not
  # cosmetic, and spec/requests/campaign_progress_spec.rb pins it.
  def donor_count
    paid_donations.distinct.count(:donor_email)
  end

  def money(value) = MoneySerializer.call(value, locale: locale)
end
