# frozen_string_literal: true

# The simulated payment gateway (D-08). Enqueued when a donation is created, one
# job per donation — including every installment of a recurring plan, all of
# which are created up front (D-03).
#
# **`retry: false`, and that is the whole point.** A retried charge is a second
# charge. Everything else in this app can be tried again for free; this cannot,
# so a failure here stops rather than repeats. `sidekiq_options` is read by
# Sidekiq's Active Job adapter and lands in the pushed payload, so the setting
# is real at the Sidekiq level and not merely an Active Job convention.
#
# Two guards make a double-delivered job harmless anyway: the donation must
# still be `pending`, and `Donation#settle!` refuses to move anything that is
# not. Between them, a charge settles once even if this runs twice.
class ProcessDonationJob < ApplicationJob
  queue_as :default

  sidekiq_options retry: false

  # `payment_outcome` is the query param exactly as the request carried it
  # (D-08). It is passed through untouched: PaymentOutcome decides whether this
  # deployment honours it, and answers `paid` whenever it does not.
  def perform(donation_id, payment_outcome: nil)
    donation = Donation.find_by(id: donation_id)
    return if donation.nil?
    return unless chargeable?(donation)

    outcome = PaymentOutcome.resolve(payment_outcome)
    donation.settle!(outcome)

    Rails.logger.info("[ProcessDonationJob] donation #{donation.id} → #{outcome}")
  end

  private

  # D-03: an installment dated three months out is not a charge that failed, it
  # is a charge whose month has not come. Leave it pending and say nothing.
  def chargeable?(donation)
    if donation.settled?
      Rails.logger.info("[ProcessDonationJob] donation #{donation.id} already #{donation.status}; skipping")
      return false
    end

    donation.due?
  end
end
