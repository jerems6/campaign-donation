# frozen_string_literal: true

require "rails_helper"

# The nav's combined `EN | ILS` dropdown: the language toggle and the four
# currency chips in one control, closed by `Done`.
#
# The thing worth asserting here is not that the menu opens. It is that **both
# controls are navigations** (D-05): locale and currency are URL path segments,
# so choosing one means going to a different URL and having the server render
# the page in that language and price it in that currency. If either ever became
# client state, these would fail on the URL rather than on the content.
RSpec.describe "Localization menu", type: :system do
  let(:campaign) { create(:campaign, slug: "orange-garden") }

  before do
    create(:campaign_content, :english, campaign: campaign)
    create(:campaign_content, :hebrew, campaign: campaign)
    create(:amount_tier, campaign: campaign, amount_ils_minor: 18_000, position: 0,
                         label_en: "Plant a Tree of Life", label_he: "נטיעת עץ חיים")
    create(:exchange_rate, currency: :usd, rate_to_ils: 3.72)
    create(:exchange_rate, currency: :cad, rate_to_ils: 2.68)
    create(:exchange_rate, currency: :gbp, rate_to_ils: 4.71)
  end

  it "holds both controls behind one trigger" do
    visit "/en/ils/campaigns/orange-garden"

    expect(page).to have_css('[data-testid="localization-trigger"]', text: "EN")
    expect(page).to have_css('[data-testid="localization-trigger"]', text: "ILS")
    expect(page).to have_no_css('[data-testid="localization-menu"]')

    find('[data-testid="localization-trigger"]').click

    within '[data-testid="localization-menu"]' do
      expect(page).to have_link("English")
      expect(page).to have_link("עברית")
      expect(page).to have_text("Select currency for tax receipt purposes")
      %w[ILS USD CAD GBP].each { |code| expect(page).to have_css(%([data-testid="currency-option-#{code}"])) }
      expect(page).to have_button("Done")
    end
  end

  it "changes the locale by navigating to the he URL" do
    visit "/en/ils/campaigns/orange-garden"

    find('[data-testid="localization-trigger"]').click
    find('[data-testid="locale-option-he"]').click

    expect(page).to have_current_path("/he/ils/campaigns/orange-garden")
    expect(page).to have_css('[data-testid="campaign-title"]', text: "הגן הכתום")
    expect(page).to have_css('[data-testid="amount-tier"]', text: "נטיעת עץ חיים")
    expect(page).to have_css('[data-testid="localization-trigger"]', text: "HE")
  end

  # The currency chip changes the amount tiers — the form's defaults, and the
  # only number on the page the viewer's preference is allowed to move (D-04).
  it "changes the currency by navigating to the gbp URL" do
    visit "/en/ils/campaigns/orange-garden"

    expect(page).to have_css('[data-testid="amount-tier"]', text: "₪180")

    find('[data-testid="localization-trigger"]').click
    find('[data-testid="currency-option-GBP"]').click

    expect(page).to have_current_path("/en/gbp/campaigns/orange-garden")
    # ₪180 at 4.71 ILS/£.
    expect(page).to have_css('[data-testid="amount-tier"]', text: "£38.22")
    expect(page).to have_css('[data-testid="localization-trigger"]', text: "GBP")
  end

  it "keeps the currency when the language changes, and the language when the currency does" do
    visit "/he/gbp/campaigns/orange-garden"

    find('[data-testid="localization-trigger"]').click
    find('[data-testid="locale-option-en"]').click

    expect(page).to have_current_path("/en/gbp/campaigns/orange-garden")

    find('[data-testid="localization-trigger"]').click
    find('[data-testid="currency-option-CAD"]').click

    expect(page).to have_current_path("/en/cad/campaigns/orange-garden")
  end

  it "closes on Done without changing anything" do
    visit "/en/ils/campaigns/orange-garden"

    find('[data-testid="localization-trigger"]').click
    expect(page).to have_css('[data-testid="localization-menu"]')

    click_on "Done"

    expect(page).to have_no_css('[data-testid="localization-menu"]')
    expect(page).to have_current_path("/en/ils/campaigns/orange-garden")
  end

  it "closes on a click outside it" do
    visit "/en/ils/campaigns/orange-garden"

    find('[data-testid="localization-trigger"]').click
    expect(page).to have_css('[data-testid="localization-menu"]')

    find('[data-testid="campaign-title"]').click

    expect(page).to have_no_css('[data-testid="localization-menu"]')
  end

  # The options are built from `availableLocales` / `availableCurrencies`, which
  # the server derives from the same constants the route constraints were copied
  # from — so the control cannot offer a segment the router would redirect away
  # from (D-13). Walking the model constants here is the check that stays true
  # when a locale or a currency is added.
  it "offers exactly the segments the router accepts" do
    visit "/en/ils/campaigns/orange-garden"
    find('[data-testid="localization-trigger"]').click

    CampaignContent::LOCALES.each_value do |locale|
      expect(page).to have_css(%([data-testid="locale-option-#{locale}"]))
    end

    CurrencyEnum::CURRENCIES.each_value do |currency|
      option = find(%([data-testid="currency-option-#{currency}"]))
      # `[:href]` is the resolved absolute URL, so compare the path.
      expect(URI.parse(option[:href]).path).to eq("/en/#{currency.downcase}/campaigns/orange-garden")
    end
  end
end
