# frozen_string_literal: true

require "rails_helper"

# The campaign page as a browser actually renders it.
#
# Phase 4's version of this file proved the Rails → Inertia → Vue round trip
# against a deliberately ugly template. Phase 5 replaced that template wholesale,
# so these are rewritten around the real markup — but the assertion that has to
# survive any rewrite is still here and still the point of the file: **a masked
# donor's name is absent from the rendered document, because it was absent from
# the payload** (D-07). That is a property of the serializer, and this is the
# check that would notice if a template ever started rendering something the
# server had gone to the trouble of withholding.
RSpec.describe "Campaign page", type: :system do
  let(:campaign) do
    create(:campaign, slug: "orange-garden", goal_ils_minor: 100_000, accent_color: "#F5811F")
  end

  let!(:english) { create(:campaign_content, :english, campaign: campaign) }

  before do
    create(:amount_tier, campaign: campaign, amount_ils_minor: 18_000, position: 0,
                         label_en: "Plant a Tree of Life")
    create(:donation, :paid, :with_comment, campaign: campaign,
                                            donor_first_name: "Gili", donor_last_name: "Hart")
    create(:donation, :paid, :amount_only, campaign: campaign,
                                           donor_first_name: "Dana", donor_last_name: "Levi")
  end

  it "renders the campaign, its progress and its donations" do
    visit "/en/ils/campaigns/orange-garden"

    expect(page).to have_css('[data-testid="campaign-title"]', text: "The Orange Garden")
    expect(page).to have_css('[data-testid="campaign-subtitle"]', text: "5,000 fruit trees")

    # ₪360 of a ₪1,000 goal from two donors.
    expect(page).to have_css('[data-testid="progress-raised"]', text: "₪360")
    expect(page).to have_css('[data-testid="progress-percent"]', text: "36")
    expect(page).to have_css('[data-testid="progress-goal"]', text: "₪1,000")
    expect(page).to have_css('[data-testid="progress-donor-count"]', text: "2")

    expect(page).to have_css('[data-testid="amount-tier"]', text: "Plant a Tree of Life")
    expect(page).to have_css('[data-testid="donation-card"]', count: 2)
  end

  # The bar is an SVG line, not a div with a background (D-11a), and the marker
  # is the campaign's own accent colour rather than a fixed one.
  it "draws the progress bar as an SVG line with the campaign's accent marker" do
    visit "/en/ils/campaigns/orange-garden"

    expect(page).to have_css('[data-testid="progress-bar"] line[data-testid="progress-bar-fill"]',
                             visible: :all)

    marker = find('[data-testid="progress-bar-marker"]', visible: :all)
    # The custom property is set from campaign.accentColor on the page root; the
    # computed fill is what the browser actually resolved it to.
    expect(marker.style("fill")["fill"]).to eq("rgb(245, 129, 31)")
  end

  it "renders the authored body as HTML and adds no second section heading" do
    english.update!(body: <<~HTML)
      <h4 class="MenuItemAbout-module__header___wpi2I"><span>About the Project</span></h4>
      <p>Ten years ago this was sand.</p>
    HTML

    visit "/en/ils/campaigns/orange-garden"

    # Server-rendered HTML, not escaped text.
    expect(page).to have_css('[data-testid="campaign-body"] h4', text: "About the Project")
    # The body brings its own heading; the page must not print a second one.
    expect(page).to have_css('[data-testid="campaign-body"]')
    expect(page).to have_text("About the Project", count: 1)
  end

  # Leaderboard, Teams, Non-Profit Info and Updates are out of scope (D-00). The
  # strip renders all five for fidelity, and the four with nothing behind them
  # have to be visibly inert rather than links that 404.
  it "renders every tab but leaves the out-of-scope four inert" do
    visit "/en/ils/campaigns/orange-garden"

    expect(page).to have_css('[data-testid="tab-project-info"]')
    expect(find('[data-testid="tab-project-info"]')).not_to be_disabled

    %w[leaderboard teams non-profit-info updates].each do |tab|
      element = find(%([data-testid="tab-#{tab}"]))
      expect(element).to be_disabled
      expect(element.tag_name).to eq("button")
    end

    # Nothing in the strip is a link, so nothing in it can be a broken one.
    expect(page).to have_no_css('[data-testid="tab-strip"] a')
  end

  it "shows the cover images as a carousel with one dot per image" do
    english.cover_images.attach(
      io: StringIO.new("first"), filename: "cover-1.jpg", content_type: "image/jpeg",
      identify: false
    )
    english.cover_images.attach(
      io: StringIO.new("second"), filename: "cover-2.jpg", content_type: "image/jpeg",
      identify: false
    )

    visit "/en/ils/campaigns/orange-garden"

    expect(page).to have_css('[data-testid="hero-carousel"]')
    # One dot per image; the track carries a third slide, a clone of the first,
    # which is how the wrap stays seamless (D-11a).
    expect(page).to have_css('[data-testid="hero-dot"]', count: 2)
    expect(page).to have_css('[data-testid="hero-slide"]', count: 3, visible: :all)
  end

  it "omits the hero entirely when the campaign has no cover images" do
    visit "/en/ils/campaigns/orange-garden"

    expect(page).to have_css('[data-testid="campaign-title"]')
    expect(page).to have_no_css('[data-testid="hero-carousel"]')
  end

  # The one assertion carried forward from Phase 4 unchanged in intent.
  it "never puts a masked donor's name in the document" do
    visit "/en/ils/campaigns/orange-garden"

    expect(page).to have_css('[data-testid="donation-card"]', count: 2)
    expect(page).to have_no_text("Dana")
    expect(page).to have_no_text("Levi")
  end

  it "renders the Hebrew content at the he URL" do
    create(:campaign_content, :hebrew, campaign: campaign)

    visit "/he/ils/campaigns/orange-garden"

    expect(page).to have_css('[data-testid="campaign-title"]', text: "הגן הכתום")
    # he-IL puts the symbol after the amount (D-05); RTL layout is Phase 7.
    expect(page).to have_css('[data-testid="progress-raised"]', text: "360 ₪")
  end

  it "redirects the bare hostname to the campaign" do
    visit "/"

    expect(page).to have_current_path("/en/ils/campaigns/orange-garden")
    expect(page).to have_css('[data-testid="campaign-title"]')
  end
end
