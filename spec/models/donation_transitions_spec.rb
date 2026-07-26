# frozen_string_literal: true

require 'rails_helper'

# D-08's state machine: pending → paid | failed, once, and nothing else.
RSpec.describe Donation, 'status transitions (D-08)' do
  describe '#mark_paid!' do
    it 'moves a pending donation to paid' do
      donation = create(:donation)

      expect { donation.mark_paid! }.to change { donation.reload.status }.from('pending').to('paid')
    end
  end

  describe '#mark_failed!' do
    it 'moves a pending donation to failed' do
      donation = create(:donation)

      expect { donation.mark_failed! }.to change { donation.reload.status }.from('pending').to('failed')
    end
  end

  describe '#settle!' do
    it 'refuses to settle a donation that is already paid' do
      donation = create(:donation, :paid)

      expect { donation.mark_failed! }.to raise_error(described_class::InvalidTransition, /already paid/)
      expect(donation.reload).to be_paid
    end

    it 'refuses to settle a donation that has already failed' do
      donation = create(:donation, :failed)

      expect { donation.mark_paid! }.to raise_error(described_class::InvalidTransition, /already failed/)
      expect(donation.reload).to be_failed
    end

    it 'refuses to charge the same donation twice' do
      # The guard that makes ProcessDonationJob's `retry: false` belt *and*
      # braces: even a job delivered twice cannot settle a donation twice.
      donation = create(:donation)
      donation.mark_paid!

      expect { donation.mark_paid! }.to raise_error(described_class::InvalidTransition)
    end

    it 'refuses to move a donation back to pending' do
      donation = create(:donation)

      expect { donation.settle!('pending') }.to raise_error(described_class::InvalidTransition, /not a settled status/)
      expect(donation.reload).to be_pending
    end

    it 'refuses a status that is not a status at all' do
      donation = create(:donation)

      expect { donation.settle!('refunded') }.to raise_error(described_class::InvalidTransition)
    end
  end

  describe '#settled?' do
    it 'is true once a donation has been charged, either way' do
      expect(build(:donation)).not_to be_settled
      expect(build(:donation, :paid)).to be_settled
      expect(build(:donation, :failed)).to be_settled
    end
  end

  describe '#due? and .due (D-03)' do
    it "is due once its month has come round" do
      expect(build(:donation, scheduled_on: Date.current)).to be_due
      expect(build(:donation, scheduled_on: 1.day.ago.to_date)).to be_due
      expect(build(:donation, scheduled_on: 1.day.from_now.to_date)).not_to be_due
    end

    it 'selects only what may be charged today' do
      today = create(:donation, scheduled_on: Date.current)
      overdue = create(:donation, scheduled_on: 2.months.ago.to_date)
      create(:donation, scheduled_on: 1.month.from_now.to_date)
      create(:donation, :paid, scheduled_on: Date.current)

      expect(described_class.chargeable).to contain_exactly(today, overdue)
    end
  end

  describe '.publicly_visible after a charge (D-08)' do
    it 'shows a donation only once it is paid' do
      donation = create(:donation)

      expect(described_class.publicly_visible).to be_empty

      donation.mark_paid!

      expect(described_class.publicly_visible).to contain_exactly(donation)
    end

    it 'never shows a failed charge' do
      donation = create(:donation)
      donation.mark_failed!

      expect(described_class.publicly_visible).to be_empty
    end

    it 'excludes pending and failed donations from the page and its totals' do
      paid = create(:donation)
      pending = create(:donation)
      failed = create(:donation)
      paid.mark_paid!
      failed.mark_failed!

      expect(described_class.publicly_visible).to contain_exactly(paid)
      expect(described_class.publicly_visible).not_to include(pending, failed)
    end
  end

  describe '#owning_dedication (D-02, D-09)' do
    it 'is a one-time donation own dedication' do
      donation = create(:donation, :with_dedication)

      expect(donation.owning_dedication).to eq(donation.dedication)
    end

    it "is the plan's dedication for an installment, which carries none of its own" do
      plan = create(:recurring_plan, :with_dedication, :with_installments)
      installment = plan.donations.first

      expect(installment.dedication).to be_nil
      expect(installment.owning_dedication).to eq(plan.dedication)
    end

    it 'is nil when nobody dedicated anything' do
      expect(create(:donation).owning_dedication).to be_nil
    end
  end
end
