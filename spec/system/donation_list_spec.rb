# frozen_string_literal: true

require "rails_helper"

# "Recent donations" in the browser: the three card variants, comment
# truncation, and the Show more paging that is the whole reason `donations` is
# an Inertia merge prop.
RSpec.describe "Recent donations", type: :system do
  let(:campaign) { create(:campaign, slug: "orange-garden") }

  before { create(:campaign_content, :english, campaign: campaign) }

  # D-07's three modes, which the payload expresses as which keys are present
  # (D-13) and the card expresses as which elements it renders. There is no
  # `privacy` field to branch on and there is not meant to be.
  describe "the three privacy modes" do
    it "renders name and amount for a public donation" do
      create(:donation, :paid, campaign: campaign,
                               donor_first_name: "Gili", donor_last_name: "Hart")

      visit "/en/ils/campaigns/orange-garden"

      card = find('[data-testid="donation-card"]')
      expect(card).to have_css('[data-testid="donation-amount"]', text: "₪180")
      expect(card).to have_css('[data-testid="donation-donor-name"]', text: "Gili Hart")
      expect(card).to have_css('[data-testid="donation-time"]')
    end

    it "renders the name and no amount for a name-only donation" do
      create(:donation, :paid, :name_only, campaign: campaign,
                                           donor_first_name: "Roi", donor_last_name: "Gur")

      visit "/en/ils/campaigns/orange-garden"

      card = find('[data-testid="donation-card"]')
      expect(card).to have_css('[data-testid="donation-donor-name"]', text: "Roi Gur")
      expect(card).to have_no_css('[data-testid="donation-amount"]')
      expect(card).to have_no_text("₪180")
      expect(card).to have_css('[data-testid="donation-time"]')
    end

    it "renders the amount and no name for an amount-only donation" do
      create(:donation, :paid, :amount_only, campaign: campaign,
                                             donor_first_name: "Dana", donor_last_name: "Levi")

      visit "/en/ils/campaigns/orange-garden"

      card = find('[data-testid="donation-card"]')
      expect(card).to have_css('[data-testid="donation-amount"]', text: "₪180")
      expect(card).to have_no_css('[data-testid="donation-donor-name"]')
      expect(page).to have_no_text("Dana")
      expect(card).to have_css('[data-testid="donation-time"]')
    end

    # The ILS approximation follows the amount, so masking the amount masks it
    # too — hiding one and printing the other would hide nothing (D-13).
    it "shows the ILS approximation beside a foreign-currency amount, and neither when masked" do
      create(:exchange_rate, currency: :gbp, rate_to_ils: 4.71)
      create(:donation, :paid, :in_gbp, campaign: campaign)

      # Viewed in USD, to prove the card reports the donor's currency and not the
      # viewer's (D-04).
      create(:exchange_rate, currency: :usd, rate_to_ils: 3.72)
      visit "/en/usd/campaigns/orange-garden"

      card = find('[data-testid="donation-card"]')
      expect(card).to have_css('[data-testid="donation-amount"]', text: "£50")
      expect(card).to have_css('[data-testid="donation-amount-ils"]', text: "₪235.50")
      expect(card).to have_no_text("$")
    end
  end

  describe "comment truncation" do
    let(:long_comment) do
      "Planting this one for my grandmother, who came here in 1949 with nothing " \
        "but a suitcase and a cutting from her mother's lemon tree, and who would " \
        "have loved every one of these trees."
    end

    it "truncates a long comment behind Show more and restores it with Show less" do
      create(:donation, :paid, campaign: campaign, comment: long_comment)

      visit "/en/ils/campaigns/orange-garden"

      expect(page).to have_css('[data-testid="donation-comment"]', text: "Planting this one")
      expect(page).to have_no_text("would have loved every one of these trees")

      click_on "Show more"
      expect(page).to have_text("would have loved every one of these trees")

      click_on "Show less"
      expect(page).to have_no_text("would have loved every one of these trees")
    end

    it "leaves a short comment alone" do
      create(:donation, :paid, :with_comment, campaign: campaign)

      visit "/en/ils/campaigns/orange-garden"

      expect(page).to have_css('[data-testid="donation-comment"]',
                               text: "Planting this one for my grandmother.")
      expect(page).to have_no_css('[data-testid="comment-toggle"]')
    end

    # A masked card still carries its comment and its timestamp (D-07); only the
    # name and the sum are ever withheld.
    it "shows the comment on a masked card too" do
      create(:donation, :paid, :amount_only, :with_comment, campaign: campaign)

      visit "/en/ils/campaigns/orange-garden"

      expect(page).to have_css('[data-testid="donation-comment"]', text: "my grandmother")
      expect(page).to have_no_css('[data-testid="donation-donor-name"]')
    end
  end

  # The interesting half of this phase's front end: "Show more" is a partial
  # reload of `donations` alone, and the cards it brings back are **appended**
  # rather than swapped in, because the prop is declared
  # `InertiaRails.merge(append: { items: :id })` (D-13).
  describe "Show more" do
    let(:per_page) { CampaignsController::DONATIONS_PER_PAGE }

    before do
      # Distinct timestamps so the assertions below can name a specific card;
      # the tie-break that makes identical ones safe is specced in
      # spec/requests/campaign_donations_feed_spec.rb.
      (per_page + 3).times do |index|
        create(:donation, :paid, campaign: campaign,
                                 donor_first_name: "Donor", donor_last_name: index.to_s,
                                 created_at: (index + 1).hours.ago)
      end
    end

    it "appends the next page instead of replacing the first" do
      visit "/en/ils/campaigns/orange-garden"

      expect(page).to have_css('[data-testid="donation-card"]', count: per_page)
      expect(page).to have_css('[data-testid="donation-donor-name"]', text: "Donor 0")

      click_on "Show more"

      expect(page).to have_css('[data-testid="donation-card"]', count: per_page + 3)
      # The first page is still on screen — this is an append, not a swap.
      expect(page).to have_css('[data-testid="donation-donor-name"]', text: "Donor 0")
      expect(page).to have_css('[data-testid="donation-donor-name"]', text: "Donor #{per_page + 2}")
    end

    it "stops offering itself once the feed is exhausted" do
      visit "/en/ils/campaigns/orange-garden"

      click_on "Show more"

      expect(page).to have_css('[data-testid="donation-card"]', count: per_page + 3)
      # `nextPage` is nil rather than an out-of-range number, so the button's
      # condition is a question the payload answers (D-13).
      expect(page).to have_no_css('[data-testid="donations-show-more"]')
    end

    it "does not offer Show more when the whole feed fits on one page" do
      Donation.delete_all
      create(:donation, :paid, campaign: campaign)

      visit "/en/ils/campaigns/orange-garden"

      expect(page).to have_css('[data-testid="donation-card"]', count: 1)
      expect(page).to have_no_css('[data-testid="donations-show-more"]')
    end
  end

  it "says so when there are no donations yet" do
    visit "/en/ils/campaigns/orange-garden"

    expect(page).to have_css('[data-testid="donations-empty"]')
    expect(page).to have_no_css('[data-testid="donation-card"]')
  end
end
