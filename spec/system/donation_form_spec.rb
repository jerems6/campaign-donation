# frozen_string_literal: true

require "rails_helper"

# The donation form in a browser (D-06): both steps, the submit, and the round
# trip a validation failure makes.
#
# The request specs already pin what gets written. What only a browser can show
# is the part that is not a single request: that the modal is routed, that step
# 1's state survives a failed step 2, and that a submitted donation is genuinely
# absent from the feed until the worker settles it.
RSpec.describe "The donation form", type: :system do
  let(:campaign) { create(:campaign, slug: "orange-garden") }

  before do
    create(:campaign_content, :english, campaign: campaign)
    create(:amount_tier, campaign: campaign, amount_ils_minor: 18_000, position: 0,
                         label_en: "Plant a Tree of Life", label_he: "נטיעת עץ חיים")
    create(:amount_tier, campaign: campaign, amount_ils_minor: 26_000, position: 1,
                         label_en: "Plant Two Trees", label_he: "נטיעת שני עצים")
    create(:exchange_rate, currency: :gbp, rate_to_ils: 4.71)
  end

  def fill_in_donor_details(email: "dana@example.com")
    fill_in "cd-donor-email", with: email
    fill_in "cd-donor-first-name", with: "Dana"
    fill_in "cd-donor-last-name", with: "Levi"
    fill_in "cd-donor-phone", with: "+972-52-555-0100"
  end

  describe "opening it" do
    it "opens at step 1 from the DONATE button and gives the step its own URL" do
      visit "/en/ils/campaigns/orange-garden"

      expect(page).to have_no_css('[data-testid="donation-modal"]')

      click_on "Donate"

      expect(page).to have_css('[data-testid="donation-step-amount"]', visible: :visible)
      expect(page).to have_current_path("/en/ils/campaigns/orange-garden/donate/amount")
      expect(page).to have_css('[data-testid="donation-step"]', text: "Step 1 of 2")
    end

    # The tier buttons Phase 5 rendered inert now open the form with that amount
    # already chosen. The value written is the tier's own, converted server-side.
    it "opens with the clicked tier already chosen" do
      visit "/en/ils/campaigns/orange-garden"

      all('[data-testid="amount-tier"]').last.click

      expect(find('[data-testid="purpose-amount"]').value).to eq("260")
    end

    it "reopens at the step the URL names" do
      visit "/en/ils/campaigns/orange-garden/donate/amount"

      expect(page).to have_css('[data-testid="donation-step-amount"]', visible: :visible)
    end

    it "closes back to the campaign URL" do
      visit "/en/ils/campaigns/orange-garden/donate/amount"

      find('[data-testid="donation-close"]').click

      expect(page).to have_current_path("/en/ils/campaigns/orange-garden")
      expect(page).to have_no_css('[data-testid="donation-modal"]')
    end
  end

  describe "step 1" do
    before { visit "/en/ils/campaigns/orange-garden/donate/amount" }

    it "will not continue without a well-formed amount" do
      expect(find('[data-testid="donation-continue"]')).to be_disabled

      fill_in "cd-purpose-amount", with: "1,800"
      expect(find('[data-testid="donation-continue"]')).to be_disabled

      fill_in "cd-purpose-amount", with: "180"
      expect(find('[data-testid="donation-continue"]')).not_to be_disabled
    end

    # The months selector and its live total only exist for a recurring
    # donation (D-06), and the total is the one figure on the page the client
    # formats — see app/frontend/lib/amount.ts.
    it "reveals the month count and the running total for a recurring donation" do
      fill_in "cd-purpose-amount", with: "180"
      expect(page).to have_no_css('[data-testid="months-block"]')

      choose_recurring

      expect(page).to have_css('[data-testid="months-block"]')
      find('[data-testid="months"]').find("option[value='12']").select_option
      expect(page).to have_css('[data-testid="recurring-total"]', text: "Equals: ₪2,160")
    end

    # D-06: Recipient's Name is rendered only for `memory`, and is absent — not
    # merely hidden — for `honor`, because the model refuses one on an honour
    # dedication (D-02).
    it "shows Recipient's Name for a memory dedication and not for an honour one" do
      find('[data-testid="has-dedication"]').click

      expect(page).to have_css('[data-testid="dedication-block"]')
      expect(page).to have_no_css('[data-testid="recipient-name"]')

      find('[data-testid="dedication-memory"]').click
      expect(page).to have_css('[data-testid="recipient-name"]')

      find('[data-testid="dedication-honor"]').click
      expect(page).to have_no_css('[data-testid="recipient-name"]')
    end

    it "offers exactly D-07's three privacy options and no anonymous mode" do
      options = all('[data-testid="privacy"] option').map(&:value)

      expect(options).to eq(%w[public_donation name_only amount_only])
      expect(page).to have_no_text("Anonymous")
    end
  end

  describe "a full walk through both steps" do
    it "creates a pending donation that reaches the feed only once the worker settles it" do
      visit "/en/ils/campaigns/orange-garden"
      click_on "Donate"

      fill_in "cd-purpose-amount", with: "180"
      find('[data-testid="has-comment"]').click
      fill_in_comment "Planting this one for my grandmother."
      find('[data-testid="donation-continue"]').click

      expect(page).to have_current_path("/en/ils/campaigns/orange-garden/donate/details")
      expect(page).to have_css('[data-testid="donation-step"]', text: "Step 2 of 2")

      fill_in_donor_details
      find('[data-testid="donation-submit"]').click

      # Back on the campaign page, with a notice that says what actually
      # happened: the donation exists and is not on the page yet (D-03, D-08).
      expect(page).to have_current_path("/en/ils/campaigns/orange-garden")
      expect(page).to have_css('[data-testid="flash-notice"]', text: "once the payment is confirmed")
      expect(page).to have_css('[data-testid="donations-empty"]')

      donation = Donation.sole
      expect(donation.status).to eq("pending")
      expect(donation.amount_minor).to eq(18_000)

      # The worker comes along.
      perform_enqueued_jobs
      expect(donation.reload.status).to eq("paid")

      visit "/en/ils/campaigns/orange-garden"
      card = find('[data-testid="donation-card"]')
      expect(card).to have_css('[data-testid="donation-donor-name"]', text: "Dana Levi")
      expect(card).to have_css('[data-testid="donation-amount"]', text: "₪180")
      expect(card).to have_text("Planting this one for my grandmother.")
    end

    # D-07, and the part donors are surprised by: the masking is applied
    # server-side before the payload is built, so the donor's own card is masked
    # to the donor too.
    it "masks the donor's own card exactly as it masks everyone else's" do
      submit_donation(privacy: "name_only")
      perform_enqueued_jobs

      visit "/en/ils/campaigns/orange-garden"

      card = find('[data-testid="donation-card"]')
      expect(card).to have_css('[data-testid="donation-donor-name"]', text: "Dana Levi")
      expect(card).to have_no_css('[data-testid="donation-amount"]')
      expect(card).to have_no_text("₪180")

      # The masking is about the *card*. The donation still counts: ₪180 is in
      # the progress block, because `name_only` hides how much this donor gave
      # from the feed, not from the total the campaign has raised (D-03, D-07).
      expect(find('[data-testid="progress-raised"]')).to have_text("₪180")
    end

    it "prices the donation in the currency the URL names" do
      submit_donation(path: "/en/gbp/campaigns/orange-garden", amount: "50.25")

      expect(Donation.sole).to have_attributes(currency: "gbp", amount_minor: 5_025)
    end

    it "creates all 36 months of a 36-month commitment, all pending but the first" do
      visit "/en/ils/campaigns/orange-garden/donate/amount"

      fill_in "cd-purpose-amount", with: "180"
      choose_recurring
      find('[data-testid="months"]').find("option[value='36']").select_option
      find('[data-testid="donation-continue"]').click

      fill_in_donor_details
      find('[data-testid="donation-submit"]').click

      expect(page).to have_css('[data-testid="flash-notice"]')
      expect(RecurringPlan.sole.donations.count).to eq(36)

      perform_enqueued_jobs
      statuses = RecurringPlan.sole.donations.order(:installment_number).map(&:status)
      expect(statuses.first).to eq("paid")
      expect(statuses.drop(1).uniq).to eq([ "pending" ])
    end
  end

  # The constraint this phase was told not to lose: a failure on step 2 cannot
  # discard step 1. Nothing round-trips the amount — the form state is never
  # remounted, because every navigation and the submit itself preserve it — and
  # the errors arrive as a prop (always_include_errors_hash).
  describe "a validation failure" do
    it "comes back to step 2 with the error and step 1 still filled in" do
      visit "/en/ils/campaigns/orange-garden/donate/amount"

      fill_in "cd-purpose-amount", with: "260"
      find('[data-testid="has-dedication"]').click
      fill_in "cd-dedicatee-name", with: "Sarah Levi"
      fill_in "cd-recipient-email", with: "family@example.com"
      find('[data-testid="donation-continue"]').click

      fill_in_donor_details(email: "not-an-address")
      find('[data-testid="donation-submit"]').click

      expect(page).to have_css('[data-testid="error-donor-email"]', text: "Email")
      expect(page).to have_current_path("/en/ils/campaigns/orange-garden/donate/details")
      expect(Donation.count).to eq(0)

      # Everything step 1 held is still there — the amount, the dedication and
      # the fields inside it.
      find('[data-testid="donation-back"]').click

      expect(find('[data-testid="purpose-amount"]').value).to eq("260")
      expect(find('[data-testid="dedicatee-name"]').value).to eq("Sarah Levi")
      expect(find('[data-testid="recipient-email"]').value).to eq("family@example.com")

      # And correcting it from there submits the same donation.
      find('[data-testid="donation-continue"]').click
      fill_in "cd-donor-email", with: "dana@example.com"
      find('[data-testid="donation-submit"]').click

      expect(page).to have_css('[data-testid="flash-notice"]')
      expect(Donation.sole.amount_minor).to eq(26_000)
      expect(Dedication.sole.dedicatee_name).to eq("Sarah Levi")
    end

    # The client's own guard. A donor cannot reach a submit whose amount the
    # server would reject, because step 2 is not a place the modal will stay
    # without a parseable amount — a deep link to it steps back to step 1. The
    # server-side rejection of every ugly input is pinned in
    # spec/requests/donation_creation_spec.rb.
    it "sends a deep link to step 2 back to step 1 when there is no amount yet" do
      visit "/en/ils/campaigns/orange-garden/donate/details"

      expect(page).to have_current_path("/en/ils/campaigns/orange-garden/donate/amount")
      expect(page).to have_css('[data-testid="donation-step"]', text: "Step 1 of 2")
      expect(find('[data-testid="donation-continue"]')).to be_disabled
    end
  end

  # --- helpers -------------------------------------------------------------

  def choose_recurring
    find('[data-testid="frequency-recurring"]').click
  end

  def fill_in_comment(text)
    find('[data-testid="comment"]').set(text)
  end

  def submit_donation(path: "/en/ils/campaigns/orange-garden", amount: "180", privacy: nil)
    visit "#{path}/donate/amount"

    fill_in "cd-purpose-amount", with: amount
    find('[data-testid="privacy"]').find("option[value='#{privacy}']").select_option if privacy
    find('[data-testid="donation-continue"]').click

    fill_in_donor_details
    find('[data-testid="donation-submit"]').click

    expect(page).to have_css('[data-testid="flash-notice"]')
  end
end
