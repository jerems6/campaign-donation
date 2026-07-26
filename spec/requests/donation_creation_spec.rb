# frozen_string_literal: true

require "rails_helper"

# POST /:locale/:currency/campaigns/:slug/donations — the first thing in this app
# that writes (D-06 step 2).
#
# What it has to get right, and what each group below is here to hold:
#
#   - the row is created `pending` and handed to ProcessDonationJob (D-08);
#   - the FX snapshot is taken at creation and a plan is priced once (D-04);
#   - a recurring submit produces N installments, all pending, all carrying the
#     same rate (D-03, D-04);
#   - a dedication is one record on the right owner, and its notification is
#     enqueued when the charge is paid — never on creation, never delivered
#     (D-09);
#   - privacy is the donor's three choices and nothing else (D-07);
#   - and the amount is parsed from a string without ever becoming a Float.
RSpec.describe "Creating a donation" do
  let(:campaign) { create(:campaign, slug: "orange-garden") }

  # The D-04 fallback rates, as db/seeds.rb states them. A donation in a
  # currency with no rate on file cannot be priced and must not be created.
  before do
    create(:campaign_content, :english, campaign: campaign)
    create(:exchange_rate, currency: :usd, rate_to_ils: 3.72)
    create(:exchange_rate, currency: :cad, rate_to_ils: 2.68)
    create(:exchange_rate, currency: :gbp, rate_to_ils: 4.71)
  end

  # The shape the client posts: D-06's field names, nested exactly as
  # `useForm` holds them.
  def form(**overrides)
    {
      recurring: false,
      currency: "ILS",
      purposeAmount: "180",
      months: 12,
      comment: "",
      privacy: "public_donation",
      dedication: {
        hasDedication: false, dedicationType: "honor", name: "",
        recipientName: "", email: "", personalMessage: ""
      },
      donor: {
        email: "dana@example.com", firstName: "Dana", lastName: "Levi",
        phone: "+972-52-555-0100"
      },
      receipt: { differs: false, name: "", idNumber: "", foreignEntity: false }
    }.deep_merge(overrides)
  end

  def donate(currency: "ils", locale: "en", params: {}, **overrides)
    post "/#{locale}/#{currency}/campaigns/orange-garden/donations",
         params: form(**overrides).merge(params), as: :json
  end

  describe "a one-time donation" do
    it "creates one pending donation and redirects to the campaign page" do
      expect { donate }.to change(Donation, :count).by(1)

      donation = Donation.sole
      expect(donation).to have_attributes(
        campaign: campaign,
        status: "pending",
        amount_minor: 18_000,
        # The enum reads back its key, not the stored ISO code — `Money` upcases
        # it at every boundary, which is why the payload says "ILS".
        currency: "ils",
        recurring_plan: nil,
        installment_number: nil,
        scheduled_on: Date.current
      )

      # 303, not 302: Inertia needs the browser to follow a POST redirect with a
      # GET, and a 302 would re-POST.
      expect(response).to have_http_status(:see_other)
      expect(response).to redirect_to("/en/ils/campaigns/orange-garden")
    end

    it "hands the donation to the payment worker (D-08)" do
      expect { donate }.to have_enqueued_job(ProcessDonationJob)
        .with(Integer, payment_outcome: nil)
    end

    # D-08: a donation is created pending and nothing else settles it. The feed
    # is paid-only, so this is also the reason the submit's own response cannot
    # show the new card.
    it "does not put the donation on the page until the worker settles it" do
      donate

      expect(campaign.donations.publicly_visible).to be_empty

      perform_enqueued_jobs
      expect(campaign.donations.publicly_visible.map(&:status)).to eq([ "paid" ])
    end

    it "writes the donor block, including the receipt fields" do
      donate(receipt: { differs: true, name: "Levi Family Foundation",
                        idNumber: "514238866", foreignEntity: true })

      expect(Donation.sole).to have_attributes(
        donor_first_name: "Dana",
        donor_last_name: "Levi",
        donor_phone: "+972-52-555-0100",
        donor_receipt_name_differs: true,
        donor_receipt_name: "Levi Family Foundation",
        donor_receipt_id_number: "514238866",
        donor_receipt_foreign_entity: true
      )
    end

    # The controller does not touch the address; DonorDetails normalises it on
    # write, and the progress block's COUNT(DISTINCT donor_email) depends on it
    # (D-13). This form is the free-text source that makes it matter.
    it "leaves donor_email normalisation to the model" do
      donate(donor: { email: "  Dana@Example.COM " })

      expect(Donation.sole.donor_email).to eq("dana@example.com")
    end

    it "stores a comment and drops an empty one" do
      donate(comment: "  Planting this one for my grandmother.  ")
      expect(Donation.sole.comment).to eq("Planting this one for my grandmother.")

      Donation.delete_all
      donate(comment: "   ")
      expect(Donation.sole.comment).to be_nil
    end
  end

  # D-04: the rate is looked up at creation and written onto the row, so a later
  # rate change never restates a historical donation. The `:snapshotted` factory
  # trait exists because the plain factory states both columns outright — here
  # the request is the real thing and nothing is stated.
  describe "the FX snapshot, in each of the four currencies" do
    {
      "ils" => { rate: 1, minor: 18_000, ils_minor: 18_000 },
      "usd" => { rate: 3.72, minor: 18_000, ils_minor: 66_960 },
      "cad" => { rate: 2.68, minor: 18_000, ils_minor: 48_240 },
      "gbp" => { rate: 4.71, minor: 18_000, ils_minor: 84_780 }
    }.each do |segment, expected|
      it "prices a #{segment.upcase} donation from the rate table and snapshots it" do
        donate(currency: segment)

        donation = Donation.sole
        expect(donation).to have_attributes(
          currency: segment,
          amount_minor: expected[:minor],
          fx_rate_to_ils: expected[:rate],
          amount_ils_minor: expected[:ils_minor]
        )
        # The ISO code the payload and the receipt speak.
        expect(donation.money.currency).to eq(segment.upcase)
      end
    end

    # D-04, D-05: currency is a path segment, and changing it is a navigation.
    # The form carries the field for fidelity with jgive's shape; it is not an
    # instruction.
    it "charges in the URL's currency even when the form field contradicts it" do
      post "/en/gbp/campaigns/orange-garden/donations",
           params: form(currency: "ILS"), as: :json

      expect(Donation.sole.money.currency).to eq("GBP")
    end
  end

  describe "a recurring donation" do
    it "creates the plan and all N installments, every one of them pending" do
      expect { donate(recurring: true, months: 12) }
        .to change(RecurringPlan, :count).by(1)
        .and change(Donation, :count).by(12)

      plan = RecurringPlan.sole
      expect(plan).to have_attributes(months: 12, amount_minor: 18_000, currency: "ils")
      expect(plan.donations.map(&:status).uniq).to eq([ "pending" ])
      expect(plan.donations.order(:installment_number).map(&:installment_number)).to eq((1..12).to_a)
    end

    it "dates the installments a month apart from today (D-03)" do
      travel_to Date.new(2026, 1, 31) do
        donate(recurring: true, months: 3)

        expect(RecurringPlan.sole.donations.order(:installment_number).map(&:scheduled_on))
          .to eq([ Date.new(2026, 1, 31), Date.new(2026, 2, 28), Date.new(2026, 3, 31) ])
      end
    end

    # D-04's amendment, and the reason this path must go through
    # `RecurringPlan.create_with_installments!` rather than build rows here: the
    # rate is looked up once, at plan creation, and written onto every month.
    it "prices the whole plan once, at one rate" do
      donate(currency: "gbp", recurring: true, months: 36)

      installments = RecurringPlan.sole.donations
      expect(installments.count).to eq(36)
      expect(installments.map(&:fx_rate_to_ils).uniq).to eq([ BigDecimal("4.71") ])
      expect(installments.map(&:amount_ils_minor).uniq).to eq([ 84_780 ])
    end

    # D-03: a 36-month ₪180 plan contributes ₪180 to the goal today, not ₪6,480,
    # because the worker charges only what is due.
    it "settles only the month that has come round" do
      donate(recurring: true, months: 36)
      perform_enqueued_jobs

      statuses = RecurringPlan.sole.donations.order(:installment_number).map(&:status)
      expect(statuses.first).to eq("paid")
      expect(statuses.drop(1).uniq).to eq([ "pending" ])
    end

    it "copies the donor block onto every installment but writes it once on the plan" do
      donate(recurring: true, months: 2, privacy: "name_only",
             donor: { email: "Dana@Example.com" })

      plan = RecurringPlan.sole
      expect(plan.donor_email).to eq("dana@example.com")
      plan.donations.each do |installment|
        expect(installment.donor_attributes).to eq(plan.donor_attributes)
      end
    end

    it "accepts the shortest and the longest commitment D-03 allows" do
      donate(recurring: true, months: 2)
      expect(RecurringPlan.sole.donations.count).to eq(2)

      RecurringPlan.destroy_all
      donate(recurring: true, months: 36)
      expect(RecurringPlan.sole.donations.count).to eq(36)
    end
  end

  # D-07, D-13: the three modes, and what each one does to the payload. The
  # masking itself is Phase 4's serializer; what this asserts is that the form
  # can reach all three of them and nothing else.
  describe "privacy" do
    def paid_card(privacy)
      donate(privacy: privacy)
      perform_enqueued_jobs

      DonationSerializer.new(Donation.sole, locale: "en").to_h
    end

    it "defaults to a public donation carrying both name and amount" do
      expect(paid_card("public_donation")).to include(donorName: "Dana Levi", amount: hash_including(amountMinor: 18_000))
    end

    it "masks the amount out of the payload for name_only" do
      card = paid_card("name_only")

      expect(card).to include(donorName: "Dana Levi")
      expect(card.keys).not_to include(:amount, :amountIls)
    end

    # The donor sees their own card masked exactly as everyone else does,
    # because masking is applied server-side before the payload is built.
    it "masks the name out of the payload for amount_only" do
      card = paid_card("amount_only")

      expect(card).to include(amount: hash_including(amountMinor: 18_000))
      expect(card.keys).not_to include(:donorName)
    end

    it "refuses a privacy value that is not one of the three" do
      expect { donate(privacy: "anonymous") }.not_to change(Donation, :count)

      expect(response).to have_http_status(:see_other)
      expect(inertia_errors).to include("privacy")
    end
  end

  describe "dedications" do
    let(:honour) do
      { hasDedication: true, dedicationType: "honor", name: "Sarah Levi",
        recipientName: "", email: "Family@Example.com",
        personalMessage: "Thinking of you." }
    end

    it "creates the dedication on a one-time donation" do
      expect { donate(dedication: honour) }.to change(Dedication, :count).by(1)

      dedication = Dedication.sole
      expect(dedication.dedicatable).to eq(Donation.sole)
      expect(dedication).to have_attributes(
        dedication_type: "honor",
        dedicatee_name: "Sarah Levi",
        recipient_name: nil,
        recipient_email: "family@example.com",
        personal_message: "Thinking of you."
      )
    end

    it "keeps recipient_name for a memory dedication and drops it for an honour one" do
      donate(dedication: honour.merge(dedicationType: "memory", recipientName: "Yosef Levi"))
      expect(Dedication.sole.recipient_name).to eq("Yosef Levi")

      Dedication.destroy_all
      Donation.destroy_all

      # A donor who filled the field in and then switched back to `honor`: the
      # value must not be persisted, because an honour dedication carrying one
      # is invalid at the model (D-02).
      donate(dedication: honour.merge(recipientName: "Yosef Levi"))
      expect(Dedication.sole.recipient_name).to be_nil
    end

    # D-02: one commitment is one dedication record, on the plan, never copied
    # onto the months.
    it "puts a recurring dedication on the plan and on none of its installments" do
      expect { donate(recurring: true, months: 12, dedication: honour) }
        .to change(Dedication, :count).by(1)

      expect(Dedication.sole.dedicatable).to eq(RecurringPlan.sole)
      expect(Donation.where.associated(:dedication)).to be_empty
    end

    # D-09: enqueued on `pending → paid`, never on creation, and never delivered
    # while config.x.deliver_dedication_emails is false.
    it "enqueues the notification when the charge is paid, and delivers nothing" do
      expect { donate(dedication: honour) }.not_to have_enqueued_job(SendDedicationEmailJob)

      expect { perform_enqueued_jobs }.to have_enqueued_job(SendDedicationEmailJob).exactly(:once)
      expect(ActionMailer::Base.deliveries).to be_empty
    end

    it "enqueues nothing for a donation with no dedication" do
      donate
      expect { perform_enqueued_jobs }.not_to have_enqueued_job(SendDedicationEmailJob)
    end

    it "creates no donation at all when the dedication is invalid" do
      expect { donate(dedication: honour.merge(name: "", email: "not-an-address")) }
        .to change(Donation, :count).by(0).and change(Dedication, :count).by(0)

      expect(inertia_errors.keys).to include("dedication.name", "dedication.email")
    end

    # The dedication has to be on disk before the donation's after_create_commit
    # can hand it to a worker that might settle it immediately — otherwise a fast
    # worker reaches `paid` with no dedication to read and the notification
    # silently never fires. One transaction is what guarantees the ordering.
    it "writes the dedication before the charge is enqueued" do
      allow(SendDedicationEmailJob).to receive(:perform_later).and_call_original

      # Jobs run inline here, so ProcessDonationJob settles the donation the
      # instant it is enqueued — which is the ordering this example is about.
      perform_enqueued_jobs { donate(dedication: honour) }

      expect(Donation.sole.status).to eq("paid")
      expect(SendDedicationEmailJob).to have_received(:perform_later).once
    end
  end

  # The amount is the trap in this phase. Every one of these would be silently
  # accepted — and silently wrong — by a parser that reached for `to_f`.
  describe "the amount, submitted as a string" do
    {
      "180.005" => "more precision than the currency has",
      "1,800" => "a thousands separator, which `to_f` reads as 1.0",
      "180." => "a half-typed number",
      "-180" => "a negative donation",
      "0" => "nothing at all",
      "1e3" => "scientific notation, which `to_f` reads as 1000.0",
      "" => "an empty field",
      "abc" => "not a number"
    }.each do |input, why|
      it "refuses #{input.inspect} — #{why}" do
        expect { donate(purposeAmount: input) }.not_to change(Donation, :count)

        expect(response).to have_http_status(:see_other)
        expect(inertia_errors).to include("purposeAmount")
      end
    end

    it "accepts a padded whitespace amount, which is a paste and not a different number" do
      donate(purposeAmount: " 180 ")

      expect(Donation.sole.amount_minor).to eq(18_000)
    end

    it "reads decimal places exactly, without rounding through a Float" do
      donate(currency: "gbp", purposeAmount: "50.25")

      expect(Donation.sole.amount_minor).to eq(5_025)
    end

    it "refuses an out-of-range month count rather than half-building a plan" do
      expect { donate(recurring: true, months: 60) }
        .to change(RecurringPlan, :count).by(0).and change(Donation, :count).by(0)

      expect(inertia_errors).to include("months")
    end
  end

  # D-13: `always_include_errors_hash` is configured, so the errors arrive as a
  # prop on the page the failure redirects to — which is step 2 of the modal,
  # with everything the donor typed on step 1 still in the client's form state.
  describe "a validation failure" do
    it "redirects back to step 2 with the errors keyed by the fields the form renders" do
      donate(donor: { email: "not-an-address", firstName: "", lastName: "", phone: "" })

      expect(response).to have_http_status(:see_other)
      expect(response).to redirect_to("/en/ils/campaigns/orange-garden/donate/details")
      expect(inertia_errors.keys).to match_array(
        %w[donor.email donor.firstName donor.lastName donor.phone]
      )
    end

    it "names the field the way the form labels it, not the way the column is spelled" do
      donate(donor: { firstName: "" })

      expect(inertia_errors["donor.firstName"]).to start_with("First name")
    end

    it "requires the receipt name and number once the receipt box is ticked" do
      donate(receipt: { differs: true, name: "", idNumber: "" })

      expect(inertia_errors.keys).to match_array(%w[receipt.name receipt.idNumber])
    end

    it "writes nothing at all when a recurring submit fails validation" do
      expect { donate(recurring: true, months: 36, donor: { email: "" }) }
        .to change(RecurringPlan, :count).by(0).and change(Donation, :count).by(0)
    end

    # Step 1's amount is not resubmitted from the server — it never left the
    # client. What the server owes is a redirect back to a step-2 URL rather than
    # a re-render that would replace the page, and an errors hash keyed to the
    # fields on screen. Both are asserted above; the browser half is in
    # spec/system/donation_form_spec.rb.
    it "renders the campaign page again at the details step, modal open" do
      donate(donor: { email: "" })
      follow_redirect!

      expect(inertia).to render_component("Campaigns/Show")
      expect(inertia.props[:donationStep]).to eq("details")
    end
  end

  describe "the payment_outcome override (D-08)" do
    it "is honoured on a deployment that allows it" do
      donate(params: { payment_outcome: "failed" })
      perform_enqueued_jobs

      expect(Donation.sole.status).to eq("failed")
      expect(campaign.donations.publicly_visible).to be_empty
    end

    # The flag is off in config/application.rb by default and is not turned on in
    # config/environments/production.rb, so nothing user-facing may depend on the
    # param — the form never sends it and the copy never promises it.
    it "is ignored entirely when the flag is off" do
      with_x_config(allow_payment_outcome_override: false) do
        donate(params: { payment_outcome: "failed" })
        perform_enqueued_jobs
      end

      expect(Donation.sole.status).to eq("paid")
    end

    it "is not a form field" do
      donate(params: { payment_outcome: "failed" })

      expect(Donation.column_names).not_to include("payment_outcome")
    end
  end

  describe "the redirect's own page" do
    it "carries a notice that says the donation is not on the page yet" do
      donate
      follow_redirect!

      expect(inertia.props[:flash]).to eq(
        "notice" => I18n.t("donations.submitted")
      )
      # The card is genuinely absent — the notice is not covering for a feed
      # that quietly included a pending row.
      expect(inertia.props[:donations]["items"]).to be_empty
    end
  end

  describe "the campaign" do
    it "404s for a slug that names nothing, rather than creating an orphan" do
      expect {
        post "/en/ils/campaigns/no-such-campaign/donations", params: form, as: :json
      }.not_to change(Donation, :count)

      expect(response).to have_http_status(:not_found)
    end
  end

  # Every Inertia validation failure is a redirect carrying the errors in the
  # session; reading them back is one line, and it is worth naming once.
  def inertia_errors
    session[:inertia_errors].to_h.transform_keys(&:to_s)
  end
end
