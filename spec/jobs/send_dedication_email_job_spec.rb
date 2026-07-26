# frozen_string_literal: true

require 'rails_helper'

# D-09. The notification is triggered by the transition itself — a paid donation
# for the dedication's owner being recorded — so nothing has to be written onto
# the dedication to make it fire, and a donation that never reaches `paid` never
# notifies.
RSpec.describe SendDedicationEmailJob, :sidekiq do
  def notifications = enqueued_sidekiq_jobs_for(described_class)

  describe 'when it is enqueued' do
    it 'is enqueued when a one-time donation reaches paid' do
      donation = create(:donation, :with_dedication)
      clear_sidekiq_jobs

      donation.mark_paid!

      expect(notifications.sole[:arguments]).to eq([ donation.id ])
    end

    it 'is not enqueued when the donation is created' do
      create(:donation, :with_dedication)

      expect(notifications).to be_empty
    end

    it 'is not enqueued for a donation that arrives already paid' do
      # Creation is not a charge reaching paid. Only the transition notifies.
      create(:donation, :paid, :with_dedication)

      expect(notifications).to be_empty
    end

    it 'is not enqueued when the charge fails' do
      donation = create(:donation, :with_dedication, requested_payment_outcome: 'failed')

      drain_sidekiq_jobs

      expect(donation.reload).to be_failed
      expect(notifications).to be_empty
    end

    it 'is not enqueued a second time if a paid donation is saved again' do
      donation = create(:donation, :with_dedication)
      donation.mark_paid!
      clear_sidekiq_jobs

      donation.update!(comment: 'edited later')

      expect(notifications).to be_empty
    end

    it 'is not enqueued when nobody dedicated anything' do
      create(:donation)

      drain_sidekiq_jobs

      expect(notifications).to be_empty
    end

    it "is enqueued for an installment, reading the plan's dedication (D-02)" do
      plan = create(:recurring_plan, :with_dedication, :with_installments)
      installment = plan.donations.find_by!(installment_number: 1)
      clear_sidekiq_jobs

      installment.mark_paid!

      expect(installment.dedication).to be_nil
      expect(notifications.sole[:arguments]).to eq([ installment.id ])
    end
  end

  describe 'a 36-month plan with a dedication (D-09)' do
    it 'notifies once per paid installment — 36 notifications, one dedication record' do
      # The number is the decision, not an accident of the implementation: one
      # commitment is one Dedication row, but D-09 fires on each installment
      # reaching paid, so a donor who commits for three years has the recipient
      # told thirty-six times. If that is ever the wrong answer, D-09 is where
      # it changes.
      plan = create(:recurring_plan, :longest, :with_dedication)
      installments = travel_to(Date.new(2026, 1, 15)) { plan.generate_installments! }
      clear_sidekiq_jobs

      installments.each do |installment|
        travel_to(installment.scheduled_on) { ProcessDonationJob.perform_now(installment.id) }
      end

      expect(plan.donations.paid.count).to eq(36)
      expect(Dedication.count).to eq(1)
      expect(notifications.size).to eq(36)
      expect(notifications.map { |job| job[:arguments] })
        .to match_array(installments.map { |installment| [ installment.id ] })
    end
  end

  describe '#perform' do
    let(:donation) { create(:donation, :paid, :with_dedication) }

    before { ActionMailer::Base.deliveries.clear }

    it 'delivers nothing while the feature flag is off (D-09)' do
      expect { described_class.perform_now(donation.id) }
        .not_to change(ActionMailer::Base.deliveries, :size)
    end

    it 'says in the log what it would have sent' do
      allow(Rails.logger).to receive(:info)

      described_class.perform_now(donation.id)

      expect(Rails.logger).to have_received(:info).with(/delivery disabled.*#{donation.dedication.recipient_email}/)
    end

    it 'delivers to the dedication recipient once the flag is on' do
      with_x_config(deliver_dedication_emails: true) do
        expect { described_class.perform_now(donation.id) }
          .to change(ActionMailer::Base.deliveries, :size).by(1)
      end

      expect(ActionMailer::Base.deliveries.last.to).to eq([ donation.dedication.recipient_email ])
    end

    it 'sends nothing for a donation that is not paid' do
      pending_donation = create(:donation, :with_dedication)

      with_x_config(deliver_dedication_emails: true) do
        expect { described_class.perform_now(pending_donation.id) }
          .not_to change(ActionMailer::Base.deliveries, :size)
      end
    end

    it 'sends nothing when there is no dedication to notify about' do
      undedicated = create(:donation, :paid)

      with_x_config(deliver_dedication_emails: true) do
        expect { described_class.perform_now(undedicated.id) }
          .not_to change(ActionMailer::Base.deliveries, :size)
      end
    end

    it 'shrugs at a donation that is no longer there' do
      expect { described_class.perform_now(-1) }.not_to raise_error
    end
  end
end
