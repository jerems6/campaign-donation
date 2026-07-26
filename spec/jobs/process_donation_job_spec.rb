# frozen_string_literal: true

require 'rails_helper'

# The whole of D-08, driven through the real Sidekiq client: these examples run
# against the Sidekiq queue adapter in fake mode (spec/support/sidekiq.rb), so
# what they inspect is the payload Sidekiq would have pushed to Redis, and
# `drain_sidekiq_jobs` is the worker coming along to run it.
RSpec.describe ProcessDonationJob, :sidekiq do
  describe 'the retry setting (D-08)' do
    it 'never retries — a retried charge is a second charge' do
      expect(described_class.get_sidekiq_options['retry']).to be(false)
    end

    it 'carries retry: false in the payload Sidekiq actually pushes' do
      create(:donation)

      expect(enqueued_sidekiq_jobs_for(described_class).sole[:retry]).to be(false)
    end
  end

  describe 'enqueueing on creation' do
    it 'enqueues one job for the donation that was just created' do
      donation = create(:donation)

      job = enqueued_sidekiq_jobs_for(described_class).sole

      expect(job[:arguments]).to eq([ donation.id, { payment_outcome: nil } ])
      expect(job[:queue]).to eq('default')
    end

    it 'passes the requested outcome through to the worker' do
      create(:donation, requested_payment_outcome: 'failed')

      expect(enqueued_sidekiq_jobs_for(described_class).sole[:arguments].last)
        .to eq({ payment_outcome: 'failed' })
    end

    it 'enqueues one job per installment of a recurring plan (D-03)' do
      plan = create(:recurring_plan, :longest)
      clear_sidekiq_jobs

      plan.generate_installments!

      expect(enqueued_sidekiq_jobs_for(described_class).size).to eq(36)
    end

    it 'enqueues nothing for a donation that arrives already settled' do
      create(:donation, :paid)

      expect(enqueued_sidekiq_jobs_for(described_class)).to be_empty
    end
  end

  describe 'running the charge' do
    it 'settles a pending donation as paid by default' do
      donation = create(:donation)

      drain_sidekiq_jobs

      expect(donation.reload).to be_paid
    end

    it 'settles it as failed when the request asked for a failure' do
      donation = create(:donation, requested_payment_outcome: 'failed')

      drain_sidekiq_jobs

      expect(donation.reload).to be_failed
    end

    it 'ignores the override entirely when the deployment does not allow it (D-08)' do
      with_x_config(allow_payment_outcome_override: false) do
        donation = create(:donation, requested_payment_outcome: 'failed')

        drain_sidekiq_jobs

        expect(donation.reload).to be_paid
      end
    end

    it 'ignores an outcome it does not recognise' do
      donation = create(:donation, requested_payment_outcome: 'refunded')

      drain_sidekiq_jobs

      expect(donation.reload).to be_paid
    end

    it 'puts the paid donation on the page, and keeps a failed one off it' do
      paid = create(:donation)
      failed = create(:donation, requested_payment_outcome: 'failed')

      drain_sidekiq_jobs

      expect(Donation.publicly_visible).to contain_exactly(paid)
      expect(Donation.publicly_visible).not_to include(failed)
    end
  end

  describe 'what it refuses to charge' do
    it 'leaves an installment whose month has not come round alone (D-03)' do
      donation = create(:donation, scheduled_on: 2.months.from_now.to_date)

      drain_sidekiq_jobs

      expect(donation.reload).to be_pending
    end

    it 'does not settle a donation twice if the job is delivered twice' do
      donation = create(:donation)
      described_class.perform_now(donation.id)

      expect { described_class.perform_now(donation.id, payment_outcome: 'failed') }.not_to raise_error
      expect(donation.reload).to be_paid
    end

    it 'shrugs at a donation that is no longer there' do
      expect { described_class.perform_now(-1) }.not_to raise_error
    end
  end

  describe 'a 36-month plan (D-03)' do
    let(:base_date) { Date.new(2026, 1, 15) }
    let(:plan) { create(:recurring_plan, :longest) }

    it 'produces 36 pending rows and exactly one paid after processing today' do
      travel_to(base_date) do
        plan.generate_installments!

        expect(plan.donations.count).to eq(36)
        expect(plan.donations.pending.count).to eq(36)

        drain_sidekiq_jobs

        expect(plan.donations.paid.count).to eq(1)
        expect(plan.donations.pending.count).to eq(35)
        expect(plan.donations.paid.sole.installment_number).to eq(1)
      end
    end

    it 'contributes one month to the page today, not the whole commitment' do
      travel_to(base_date) do
        plan.generate_installments!
        drain_sidekiq_jobs

        expect(Donation.publicly_visible.count).to eq(1)
        expect(Donation.publicly_visible.sum(:amount_ils_minor)).to eq(plan.amount_minor)
        expect(plan.total_amount_minor).to eq(648_000) # what a naive reading would have added
      end
    end

    it 'turns installment #12 into a card on its due date and not a day earlier' do
      travel_to(base_date) do
        plan.generate_installments!
        drain_sidekiq_jobs
      end

      twelfth = plan.donations.find_by!(installment_number: 12)
      expect(twelfth.scheduled_on).to eq(Date.new(2026, 12, 15))

      travel_to(twelfth.scheduled_on - 1.day) do
        described_class.perform_now(twelfth.id)

        expect(twelfth.reload).to be_pending
      end

      travel_to(twelfth.scheduled_on) do
        # Re-enqueued rather than performed directly, so this is the same path a
        # real worker takes. Nothing in scope *schedules* that enqueue: D-03
        # deliberately has no cron, and Phase 8's demo drives it by hand.
        described_class.perform_later(twelfth.id)
        drain_sidekiq_jobs

        expect(twelfth.reload).to be_paid
        expect(Donation.publicly_visible).to include(twelfth)
      end
    end
  end
end
