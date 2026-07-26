# frozen_string_literal: true

# The D-09 dedication notification. Enqueued by Donation when a charge reaches
# `paid` — once for a one-time donation, once per paid installment for a
# recurring plan.
#
# **Nothing is delivered.** `config.x.deliver_dedication_emails` is false
# everywhere in scope, so this job builds no message and hands nothing to a
# delivery method; it logs what it would have sent and returns. The mailer and
# its templates exist and are exercised by their own spec — what the flag gates
# is the delivery, not the code.
#
# Unlike ProcessDonationJob this job is safe to retry: sending a notification
# twice is an annoyance, not a second charge, so it keeps Sidekiq's default
# retry behaviour.
class SendDedicationEmailJob < ApplicationJob
  queue_as :default

  def perform(donation_id)
    donation = Donation.find_by(id: donation_id)
    return if donation.nil?

    # Re-checked rather than trusted: the job is asynchronous, and the promise
    # D-09 makes is about *paid* donations.
    return unless donation.paid?

    # For an installment this reads through the plan — one dedication record,
    # read once per paid month (D-02).
    dedication = donation.owning_dedication
    return if dedication.nil?

    unless Rails.application.config.x.deliver_dedication_emails
      Rails.logger.info(
        "[SendDedicationEmailJob] delivery disabled; not sending the dedication " \
        "notification for donation #{donation.id} to #{dedication.recipient_email}"
      )
      return
    end

    DedicationMailer.with(donation: donation).notification.deliver_now
  end
end
