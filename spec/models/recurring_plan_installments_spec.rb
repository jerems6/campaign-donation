# frozen_string_literal: true

require 'rails_helper'

# D-03: submitting a recurring donation creates the plan and all N of its
# monthly charges at once, every one of them pending. Nothing schedules them —
# the worker charges whatever is due, which today is exactly installment #1.
RSpec.describe RecurringPlan, 'installment generation (D-03)' do
  # A date whose day-of-month exists in every month, so the ordinary case is not
  # accidentally testing the month-end rule below.
  let(:base_date) { Date.new(2026, 1, 15) }

  describe '.create_with_installments!' do
    it 'creates the plan and every one of its months in one call' do
      campaign = create(:campaign)

      plan = travel_to(base_date) do
        described_class.create_with_installments!(
          attributes_for(:recurring_plan, months: 12).merge(campaign: campaign)
        )
      end

      expect(plan.donations.count).to eq(12)
      expect(plan.donations).to all(be_pending)
    end

    it 'leaves no plan behind if the installments cannot be written' do
      # A commitment with no months on file would be a plan the worker never
      # charges and the page never shows — worse than no plan at all.
      allow_any_instance_of(described_class).to receive(:generate_installments!)
        .and_raise(ActiveRecord::RecordInvalid.new(Donation.new))

      expect do
        expect do
          described_class.create_with_installments!(attributes_for(:recurring_plan).merge(campaign: create(:campaign)))
        end.to raise_error(ActiveRecord::RecordInvalid)
      end.not_to change(described_class, :count)
    end
  end

  describe '#generate_installments!' do
    subject(:plan) { create(:recurring_plan, :longest) }

    it 'creates one pending donation per month of the commitment' do
      plan.generate_installments!

      expect(plan.donations.count).to eq(36)
      expect(plan.donations).to all(be_pending)
      expect(plan.donations.pluck(:installment_number).sort).to eq((1..36).to_a)
    end

    it 'dates them a month apart, starting today' do
      travel_to(base_date) { plan.generate_installments! }

      dates = plan.donations.order(:installment_number).pluck(:scheduled_on)

      expect(dates.first).to eq(base_date)
      expect(dates[11]).to eq(Date.new(2026, 12, 15))
      expect(dates.last).to eq(Date.new(2028, 12, 15))
    end

    it 'leaves exactly one installment due on the day the plan is created' do
      travel_to(base_date) do
        plan.generate_installments!

        expect(plan.donations.chargeable.count).to eq(1)
        expect(plan.donations.chargeable.sole.installment_number).to eq(1)
      end
    end

    it 'does not drift earlier when a plan starts on a day February does not have' do
      # Each date is advanced from the plan's start, not from the previous
      # installment, so February clamps to the 28th and March returns to the 31st.
      travel_to(Date.new(2026, 1, 31)) { plan.generate_installments! }

      dates = plan.donations.order(:installment_number).pluck(:scheduled_on)

      expect(dates[0]).to eq(Date.new(2026, 1, 31))
      expect(dates[1]).to eq(Date.new(2026, 2, 28))
      expect(dates[2]).to eq(Date.new(2026, 3, 31))
    end

    it 'is idempotent — a retried submit cannot double a donor commitment' do
      plan.generate_installments!

      expect { plan.generate_installments! }.not_to change(Donation, :count)
      expect(plan.donations.count).to eq(36)
    end
  end

  describe 'what an installment inherits (D-02)' do
    subject(:plan) do
      create(:recurring_plan, :with_comment, :name_only, :different_receipt_name,
             months: 3, amount_minor: 26_000)
    end

    let(:installment) { plan.generate_installments!.first }

    it 'copies every donor field the plan carries' do
      # Asserted across the whole list rather than field by field, so a donor
      # field added to DonorDetails later cannot be silently left uncopied.
      expect(installment.attributes.slice(*DonorDetails::COPIED_ATTRIBUTES))
        .to eq(plan.attributes.slice(*DonorDetails::COPIED_ATTRIBUTES))

      expect(installment.donor_full_name).to eq(plan.donor_full_name)
      expect(installment.privacy).to eq('name_only')
      expect(installment.comment).to eq(plan.comment)
    end

    it 'carries the campaign, amount and currency of the plan' do
      expect(installment.campaign_id).to eq(plan.campaign_id)
      expect(installment.amount_minor).to eq(26_000)
      expect(installment.currency).to eq(plan.currency)
    end

    it 'does not copy the dedication — one commitment is one dedication record' do
      dedication = create(:dedication, dedicatable: plan)

      installments = plan.generate_installments!

      expect(Dedication.count).to eq(1)
      expect(installments.map(&:dedication)).to all(be_nil)
      expect(installments.map(&:owning_dedication)).to all(eq(dedication))
    end
  end

  describe 'the FX rate the months are priced at (D-04)' do
    before { create(:exchange_rate, currency: :gbp, rate_to_ils: '4.71') }

    let(:plan) { create(:recurring_plan, :longest, currency: :gbp, amount_minor: 5_000) }

    it 'prices the plan once and writes that one rate onto every month' do
      # Not "each installment looks the rate up itself" — that is the same number
      # today and a different one the day generation moves anywhere else.
      expect(ExchangeRateService).to receive(:new).once.and_call_original

      plan.generate_installments!

      expect(plan.donations.pluck(:fx_rate_to_ils).uniq).to eq([ BigDecimal('4.71') ])
      expect(plan.donations.pluck(:amount_ils_minor).uniq).to eq([ 23_550 ])
    end

    it 'is unaffected by a later rate change' do
      plan.generate_installments!

      ExchangeRate.find_by(currency: 'GBP').update!(rate_to_ils: '9.99')

      expect(plan.donations.reload.pluck(:fx_rate_to_ils).uniq).to eq([ BigDecimal('4.71') ])
    end
  end
end
