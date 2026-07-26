# frozen_string_literal: true

# The message a dedication's recipient would receive when a donation made in
# someone's honour or memory is paid (D-09).
#
# **What it deliberately does not say: the amount.** A dedication notification
# needs the donor's name for the personal message to make any sense, but the sum
# is between the donor and the campaign — leaving it out also means the D-07
# privacy modes, which govern what a *card on the page* renders, never have to
# be reinterpreted for a private message the donor themselves addressed.
#
# Rendered in `I18n.locale`, which for a job means the default locale: nothing
# in the schema records which language the donor filled the form in. Phase 7
# should decide whether that wants a column or a locale argument on the job.
class DedicationMailer < ApplicationMailer
  # Params: `donation` — the paid donation whose charge triggered this.
  def notification
    @donation = params.fetch(:donation)
    @dedication = @donation.owning_dedication
    @campaign_title = campaign_title

    mail(to: @dedication.recipient_email, subject: subject)
  end

  private

  def subject
    t(".subject.#{@dedication.dedication_type}",
      donor: @donation.donor_full_name,
      dedicatee: @dedication.dedicatee_name)
  end

  # Falls back to the default locale's content: a campaign always has one, and a
  # missing title should not be the reason a notification is unsendable.
  def campaign_title
    campaign = @donation.campaign
    content = campaign.content_for(I18n.locale) || campaign.content_for(I18n.default_locale)
    content&.title
  end
end
