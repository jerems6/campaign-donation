# frozen_string_literal: true

# The write side: one action, and the first one in this app that creates
# anything (D-06 step 2).
#
# It is deliberately thin. `DonationSubmission` owns the translation between the
# form's field names and the models', the transaction that keeps the dedication
# ahead of the charge, and the routing between a one-time donation and
# `RecurringPlan.create_with_installments!`. What lives here is the three things
# only a controller knows: which campaign, which currency, and where the browser
# goes next.
#
# **The currency is the URL's, not the form's** (D-04, D-05). `LocalisedUrl` has
# already normalised the `/:locale/:currency/` segments, and that is what the
# donation is priced in. The form carries a `currency` field because D-06 records
# one — jgive's own shape — but changing currency is a navigation, which Phase 5
# built, and a submitted field cannot be used to charge in a currency the page
# was never priced in.
#
# **Both outcomes are redirects, and both are 303.** Inertia requires a 303 after
# a POST so the browser follows it with a GET; a 302 would re-POST. Success lands
# on the campaign page, failure back on step 2 of the modal with the errors as a
# prop — which is why the modal has a URL at all.
class DonationsController < InertiaController
  include LocalisedUrl

  # The client posts D-06's field names at the top level, not wrapped in a
  # `donation` key. ParamsWrapper would helpfully add one anyway — a partial copy
  # of the body under a name nothing reads — which then shows up as an
  # "Unpermitted parameter: :donation" line on every submit. Turning it off makes
  # the params exactly what was sent.
  wrap_parameters format: []

  def create
    submission = DonationSubmission.new(
      campaign: campaign,
      currency: current_currency,
      params: donation_params,
      payment_outcome: params[PaymentOutcome::PARAM]
    )

    if submission.save
      redirect_to campaign_path(slug: campaign.slug),
                  status: :see_other,
                  notice: I18n.t("donations.submitted")
    else
      redirect_to campaign_donate_path(slug: campaign.slug, step: "details"),
                  status: :see_other,
                  inertia: { errors: submission.errors }
    end
  end

  private

  # No `includes` here, unlike `CampaignsController#campaign`: this action
  # renders nothing. The redirect's own request loads the page.
  def campaign
    @campaign ||= Campaign.find_by!(slug: params[:slug])
  end

  # Read from the top level rather than from a wrapped `donation` key, because
  # the client posts the form's own object graph — Inertia's `useForm` sends
  # exactly what it holds — and that graph is D-06's field names, nested under
  # `donor`, `receipt` and `dedication`.
  #
  # `payment_outcome` is not permitted here on purpose: it is a query param on
  # the request, not a form field (D-08), and it is read straight off `params`
  # and handed through untouched. `PaymentOutcome.resolve` is the single place
  # that decides whether this deployment honours it at all.
  #
  # The route segments are dropped before permitting, and `:currency` is the
  # reason that is not cosmetic: it is both a path segment and a D-06 form field,
  # and Rails merges path params last, so `params[:currency]` here is the URL's
  # `"ils"` and not the form's `"ILS"`. Removing it makes the rule above
  # structural — the submission is handed no currency at all and takes the one
  # the controller resolved.
  def donation_params
    params
      .except(:controller, :action, :locale, :currency, :slug, PaymentOutcome::PARAM)
      .permit(
        :recurring, :purposeAmount, :months, :comment, :privacy,
        donor: %i[email firstName lastName phone],
        receipt: %i[differs name idNumber foreignEntity],
        dedication: %i[hasDedication dedicationType name recipientName email personalMessage]
      )
  end
end
