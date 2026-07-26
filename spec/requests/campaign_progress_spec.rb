# frozen_string_literal: true

require "rails_helper"

# The progress block: raised, percent, donor count, goal — all from paid
# donations only (D-03, D-08), all in ILS (D-04).
RSpec.describe "Campaign progress" do
  # ₪1,000 goal, so the arithmetic is readable.
  let(:campaign) { create(:campaign, slug: "orange-garden", goal_ils_minor: 100_000) }

  before { create(:campaign_content, :english, campaign: campaign) }

  def progress
    inertia.props[:progress]
  end

  it "reports zero on a campaign with no donations" do
    get "/en/ils/campaigns/orange-garden"

    expect(progress).to include(
      "raised" => { "amountMinor" => 0, "currency" => "ILS", "formatted" => "₪0" },
      "percent" => 0,
      "donorCount" => 0
    )
  end

  it "counts paid donations and ignores pending and failed ones" do
    create(:donation, :paid, :snapshotted, campaign: campaign, amount_minor: 25_000)   # ₪250
    create(:donation, :snapshotted, campaign: campaign, amount_minor: 50_000)          # pending
    create(:donation, :failed, :snapshotted, campaign: campaign, amount_minor: 50_000) # failed

    get "/en/ils/campaigns/orange-garden"

    expect(progress["raised"]["amountMinor"]).to eq(25_000)
    expect(progress["percent"]).to eq(25)
    expect(progress["donorCount"]).to eq(1)
  end

  it "credits a foreign-currency donation at the rate snapshotted on it (D-04)" do
    # £50 at 4.71 — the snapshot, not today's rate.
    create(:donation, :paid, :in_gbp, campaign: campaign)

    get "/en/ils/campaigns/orange-garden"

    expect(progress["raised"]).to eq(
      "amountMinor" => 23_550, "currency" => "ILS", "formatted" => "₪235.50"
    )
  end

  it "does not shift when a rate later moves" do
    create(:donation, :paid, :in_gbp, campaign: campaign)
    create(:exchange_rate, currency: :gbp, rate_to_ils: 9.99)

    get "/en/ils/campaigns/orange-garden"

    expect(progress["raised"]["amountMinor"]).to eq(23_550)
  end

  it "adds one month's charge for a 36-month plan, not its whole total (D-03)" do
    plan = create(:recurring_plan, :longest, :with_installments, campaign: campaign,
                                                                 amount_minor: 18_000)
    plan.donations.order(:installment_number).first.mark_paid!

    get "/en/ils/campaigns/orange-garden"

    # ₪180 today, not ₪6,480.
    expect(progress["raised"]["amountMinor"]).to eq(18_000)
    expect(progress["percent"]).to eq(18)
  end

  it "counts donors, not donations, so a recurring donor is counted once" do
    plan = create(:recurring_plan, :with_installments, campaign: campaign,
                                                       donor_email: "dana@example.com")
    plan.donations.order(:installment_number).limit(3).each(&:mark_paid!)
    create(:donation, :paid, campaign: campaign, donor_email: "gili@example.com")

    get "/en/ils/campaigns/orange-garden"

    expect(campaign.donations.paid.count).to eq(4)
    expect(progress["donorCount"]).to eq(2)
  end

  # Phase 6 submits donor_email as free text, so the same person will arrive
  # cased and spaced differently on different visits. DonorDetails normalises on
  # write; if that ever goes, this campaign reports three donors instead of one.
  it "counts one donor across differently-cased and padded email submissions" do
    create(:donation, :paid, campaign: campaign, donor_email: "Dana@Example.com")
    create(:donation, :paid, campaign: campaign, donor_email: "  dana@example.com  ")
    create(:donation, :paid, campaign: campaign, donor_email: "DANA@EXAMPLE.COM")

    get "/en/ils/campaigns/orange-garden"

    expect(campaign.donations.paid.count).to eq(3)
    expect(progress["donorCount"]).to eq(1)
  end

  it "rounds percent down, so an all-but-funded campaign never reports 100%" do
    create(:donation, :paid, :snapshotted, campaign: campaign, amount_minor: 99_999)

    get "/en/ils/campaigns/orange-garden"

    expect(progress["percent"]).to eq(99)
  end

  it "reports an overfunded campaign above 100% rather than clamping" do
    create(:donation, :paid, :snapshotted, campaign: campaign, amount_minor: 250_000)

    get "/en/ils/campaigns/orange-garden"

    expect(progress["percent"]).to eq(250)
  end

  it "formats the goal and the raised total per locale" do
    create(:donation, :paid, :snapshotted, campaign: campaign, amount_minor: 25_000)

    get "/he/ils/campaigns/orange-garden"

    expect(progress["raised"]["formatted"]).to eq("250 ₪")
    expect(progress["goal"]["formatted"]).to eq("1,000 ₪")
  end
end
