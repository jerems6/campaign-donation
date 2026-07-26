# frozen_string_literal: true

require "rails_helper"

# D-07's three privacy modes, asserted where they are actually enforced: in the
# payload the browser receives.
#
# The thing under test is **absence**. A `name_only` donation must not carry an
# amount and an `amount_only` donation must not carry a name — not "must not
# render one". So every example here asserts the card's key set exactly, which
# fails if a masked key reappears *and* if an unexpected one is added; the
# `not_to have_key` lines then name the specific regression in the failure
# message. `expect(...).not_to include(a, b)` is deliberately avoided: it is
# satisfied when only one of the two is missing, which is not what we mean.
#
# A note on tooling, since it is easy to reach for the wrong thing here.
# `inertia_rails` does ship a negative matcher, `have_no_prop`, but it is built
# by `define_key_absent_matcher` and checks `props.key?(...)` — **top-level props
# only**. It cannot see inside `props[:donations][:items][0]`, which is where
# every masked field lives, so these assertions read the parsed prop hash
# directly instead.
RSpec.describe "Campaign page privacy masking" do
  let(:campaign) { create(:campaign, slug: "orange-garden") }

  before { create(:campaign_content, :english, campaign: campaign) }

  # Every key a card may carry, so an example can state exactly which subset it
  # expects rather than a hand-copied list.
  def card
    inertia.props[:donations]["items"].first
  end

  def card_keys
    card.keys.map(&:to_s).sort
  end

  describe "public_donation — name and amount" do
    let!(:donation) do
      create(:donation, :paid, :with_comment, campaign: campaign,
                                              donor_first_name: "Gili", donor_last_name: "Hart")
    end

    it "carries both" do
      get "/en/ils/campaigns/orange-garden"

      expect(card_keys).to eq(%w[amount comment createdAt donorName id].sort)
      expect(card["donorName"]).to eq("Gili Hart")
      expect(card["amount"]["formatted"]).to eq("₪180")
    end
  end

  describe "name_only — the amount must be absent" do
    let!(:donation) do
      create(:donation, :paid, :name_only, :with_comment, campaign: campaign,
                                                          donor_first_name: "Roi", donor_last_name: "Gur")
    end

    it "omits the amount entirely" do
      get "/en/ils/campaigns/orange-garden"

      expect(card_keys).to eq(%w[comment createdAt donorName id].sort)
      expect(card).not_to have_key("amount")
      expect(card).not_to have_key("amountIls")
      expect(card["donorName"]).to eq("Roi Gur")
    end

    it "omits the ILS approximation too, so the sum does not leak in another currency" do
      donation.destroy!
      create(:donation, :paid, :name_only, :in_gbp, campaign: campaign)

      get "/en/ils/campaigns/orange-garden"

      expect(card).not_to have_key("amount")
      expect(card).not_to have_key("amountIls")
    end

    it "keeps the amount out of the rendered document, not just out of the props hash" do
      # A distinctive amount, and a second public donation so that the progress
      # total is *not* this donation's amount. Masking hides the card's figure;
      # it cannot hide a donation from the aggregate, and asserting against a
      # campaign whose only paid donation is the masked one would be asserting
      # the wrong thing.
      donation.destroy!
      create(:donation, :paid, :name_only, :snapshotted, campaign: campaign, amount_minor: 12_345)
      create(:donation, :paid, :snapshotted, campaign: campaign, amount_minor: 50_000)

      get "/en/ils/campaigns/orange-garden"

      # The initial page's props are embedded in the HTML response, so this is
      # the whole payload the browser is handed.
      expect(inertia.props[:progress]["raised"]["amountMinor"]).to eq(62_345)
      expect(response.body).not_to include("12345")
      expect(response.body).not_to include("123.45")
    end
  end

  describe "amount_only — the name must be absent" do
    let!(:donation) do
      create(:donation, :paid, :amount_only, :with_comment, campaign: campaign,
                                                            donor_first_name: "Dana", donor_last_name: "Levi")
    end

    it "omits the donor name entirely" do
      get "/en/ils/campaigns/orange-garden"

      expect(card_keys).to eq(%w[amount comment createdAt id].sort)
      expect(card).not_to have_key("donorName")
      expect(card["amount"]["formatted"]).to eq("₪180")
    end

    it "keeps the name out of the rendered document, not just out of the props hash" do
      get "/en/ils/campaigns/orange-garden"

      expect(response.body).not_to include("Dana")
      expect(response.body).not_to include("Levi")
    end
  end

  it "never exposes the donor's email, phone or receipt block in any mode" do
    create(:donation, :paid, campaign: campaign, donor_email: "gili@example.com",
                             donor_phone: "+972-52-555-0100")
    create(:donation, :paid, :name_only, campaign: campaign, donor_email: "roi@example.com")
    create(:donation, :paid, :amount_only, campaign: campaign, donor_email: "dana@example.com")

    get "/en/ils/campaigns/orange-garden"

    inertia.props[:donations]["items"].each do |item|
      expect(item.keys).not_to include("donorEmail")
      expect(item.keys).not_to include("donorPhone")
    end
    expect(response.body).not_to include("@example.com")
    expect(response.body).not_to include("555-0100")
  end

  it "shows the comment and the timestamp in all three modes (D-07)" do
    create(:donation, :paid, :with_comment, campaign: campaign)
    create(:donation, :paid, :name_only, :with_comment, campaign: campaign)
    create(:donation, :paid, :amount_only, :with_comment, campaign: campaign)

    get "/en/ils/campaigns/orange-garden"

    items = inertia.props[:donations]["items"]
    expect(items.size).to eq(3)
    items.each do |item|
      expect(item["comment"]).to eq("Planting this one for my grandmother.")
      expect(item["createdAt"]).to be_present
    end
  end

  it "reports no privacy field at all — presence is the whole contract" do
    create(:donation, :paid, :name_only, campaign: campaign)

    get "/en/ils/campaigns/orange-garden"

    expect(card).not_to have_key("privacy")
    expect(response.body).not_to include("name_only")
  end
end
