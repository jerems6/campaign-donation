# frozen_string_literal: true

require "rails_helper"

# The "Recent donations" feed and its "Show more" pagination, plus the D-03/D-08
# rule that only paid donations are in it at all.
RSpec.describe "Campaign donations feed" do
  let(:campaign) { create(:campaign, slug: "orange-garden") }
  let(:per_page) { CampaignsController::DONATIONS_PER_PAGE }

  before { create(:campaign_content, :english, campaign: campaign) }

  # Created oldest first, so the feed's newest-first order is the reverse of
  # this array and a page boundary is easy to name.
  def create_donations(count)
    Array.new(count) do |index|
      create(:donation, :paid, campaign: campaign, comment: "donation #{index + 1}")
    end
  end

  it "returns the first page and points at the next one" do
    create_donations(per_page + 3)

    get "/en/ils/campaigns/orange-garden"

    feed = inertia.props[:donations]
    expect(feed["items"].size).to eq(per_page)
    expect(feed).to include(
      "page" => 1, "perPage" => per_page, "totalCount" => per_page + 3,
      "totalPages" => 2, "nextPage" => 2
    )
  end

  it "returns the remainder on the last page and stops offering more" do
    create_donations(per_page + 3)

    get "/en/ils/campaigns/orange-garden", params: { page: 2 }

    feed = inertia.props[:donations]
    expect(feed["items"].size).to eq(3)
    expect(feed).to include("page" => 2, "totalPages" => 2, "nextPage" => nil)
  end

  it "does not repeat or skip a donation across the page boundary" do
    create_donations(per_page + 3)

    get "/en/ils/campaigns/orange-garden"
    first_page = inertia.props[:donations]["items"].map { |item| item["id"] }

    get "/en/ils/campaigns/orange-garden", params: { page: 2 }
    second_page = inertia.props[:donations]["items"].map { |item| item["id"] }

    expect(first_page & second_page).to be_empty
    expect((first_page + second_page).uniq.size).to eq(per_page + 3)
  end

  # `created_at` is not unique — a recurring plan writes all N installments in one
  # transaction — so the tie-break on `Donation.publicly_visible` is what makes
  # OFFSET pagination safe. Without it these two examples are the ones that break.
  it "orders deterministically when timestamps collide" do
    stamp = 1.hour.ago
    donations = create_list(:donation, 4, :paid, campaign: campaign, created_at: stamp)

    get "/en/ils/campaigns/orange-garden"

    expect(inertia.props[:donations]["items"].map { |item| item["id"] }).to eq(
      donations.map(&:id).sort.reverse
    )
  end

  it "does not repeat or skip across a page boundary when timestamps collide" do
    stamp = 1.hour.ago
    create_list(:donation, per_page + 3, :paid, campaign: campaign, created_at: stamp)

    get "/en/ils/campaigns/orange-garden"
    first_page = inertia.props[:donations]["items"].map { |item| item["id"] }

    get "/en/ils/campaigns/orange-garden", params: { page: 2 }
    second_page = inertia.props[:donations]["items"].map { |item| item["id"] }

    expect(first_page & second_page).to be_empty
    expect((first_page + second_page).uniq.size).to eq(per_page + 3)
  end

  it "orders newest first" do
    older = create(:donation, :paid, campaign: campaign, created_at: 2.days.ago)
    newer = create(:donation, :paid, campaign: campaign, created_at: 1.hour.ago)

    get "/en/ils/campaigns/orange-garden"

    expect(inertia.props[:donations]["items"].map { |item| item["id"] }).to eq([ newer.id, older.id ])
  end

  it "treats a page past the end as an empty feed, not an error" do
    create_donations(2)

    get "/en/ils/campaigns/orange-garden", params: { page: 99 }

    expect(response).to have_http_status(:ok)
    feed = inertia.props[:donations]
    expect(feed["items"]).to be_empty
    expect(feed).to include("page" => 99, "totalCount" => 2, "totalPages" => 1, "nextPage" => nil)
  end

  it "treats a missing, zero, negative or non-numeric page as the first page" do
    create_donations(2)

    [ nil, "0", "-3", "banana" ].each do |page|
      get "/en/ils/campaigns/orange-garden", params: page.nil? ? {} : { page: page }

      expect(inertia.props[:donations]["page"]).to eq(1)
      expect(inertia.props[:donations]["items"].size).to eq(2)
    end
  end

  it "counts and lists paid donations only (D-03, D-08)" do
    paid = create(:donation, :paid, campaign: campaign)
    create(:donation, campaign: campaign)          # pending
    create(:donation, :failed, campaign: campaign)

    get "/en/ils/campaigns/orange-garden"

    feed = inertia.props[:donations]
    expect(feed["totalCount"]).to eq(1)
    expect(feed["items"].map { |item| item["id"] }).to eq([ paid.id ])
  end

  it "lists one card per paid installment, not one per committed month (D-03)" do
    plan = create(:recurring_plan, :longest, :with_installments, campaign: campaign)
    plan.donations.order(:installment_number).first.mark_paid!

    get "/en/ils/campaigns/orange-garden"

    expect(inertia.props[:donations]["totalCount"]).to eq(1)
    expect(plan.donations.count).to eq(36)
  end

  it "does not include another campaign's donations" do
    create(:donation, :paid, campaign: campaign)
    create(:donation, :paid, campaign: create(:campaign))

    get "/en/ils/campaigns/orange-garden"

    expect(inertia.props[:donations]["totalCount"]).to eq(1)
  end
end
