# frozen_string_literal: true

require "rails_helper"

# Proves the Rails → Inertia → Vue round trip still works end to end now that the
# Phase 0 placeholder is gone. Phase 5 owns the real page; this only asserts that
# the props reach a mounted component — including, because it is the one thing
# that must never regress, that a masked field is missing from the rendered DOM
# because it was missing from the payload.
RSpec.describe "Campaign page", type: :system do
  let(:campaign) { create(:campaign, slug: "orange-garden", goal_ils_minor: 100_000) }

  before do
    create(:campaign_content, :english, campaign: campaign)
    create(:amount_tier, campaign: campaign, amount_ils_minor: 18_000, position: 0,
                         label_en: "Plant a Tree of Life")
    create(:donation, :paid, :with_comment, campaign: campaign,
                                            donor_first_name: "Gili", donor_last_name: "Hart")
    create(:donation, :paid, :amount_only, campaign: campaign,
                                           donor_first_name: "Dana", donor_last_name: "Levi")
  end

  it "renders the campaign props in the browser" do
    visit "/en/ils/campaigns/orange-garden"

    expect(page).to have_css('[data-testid="campaign-title"]', text: "The Orange Garden")
    expect(page).to have_css('[data-testid="progress-raised"]', text: "₪360")
    expect(page).to have_css('[data-testid="progress-percent"]', text: "36%")
    expect(page).to have_css('[data-testid="progress-donor-count"]', text: "2")
    expect(page).to have_css('[data-testid="amount-tier"]', text: "Plant a Tree of Life")
    # The rich body is server-rendered HTML, not escaped text.
    expect(page).to have_css('[data-testid="campaign-body"] h1')
    expect(page).to have_css('[data-testid="donation-card"]', count: 2)
    expect(page).to have_css('[data-testid="donation-donor-name"]', text: "Gili Hart")
  end

  it "never puts a masked donor's name in the document" do
    visit "/en/ils/campaigns/orange-garden"

    expect(page).to have_css('[data-testid="donation-card"]', count: 2)
    expect(page).to have_no_text("Dana")
    expect(page).to have_no_text("Levi")
  end

  it "redirects the bare hostname to the campaign" do
    visit "/"

    expect(page).to have_current_path("/en/ils/campaigns/orange-garden")
    expect(page).to have_css('[data-testid="campaign-title"]')
  end
end
