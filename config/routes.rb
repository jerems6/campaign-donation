Rails.application.routes.draw do
  # Vite's dev server is bound to localhost, so send 127.0.0.1 to the same host
  # to keep the asset origin consistent. Development only — in test this would
  # swallow Capybara's requests, which are served from 127.0.0.1.
  if Rails.env.development?
    constraints(host: "127.0.0.1") do
      get "(*path)", to: redirect { |params, req| "#{req.protocol}localhost:#{req.port}/#{params[:path]}" }
    end
  end

  # Reveal health status on /up that returns 200 if the app boots with no exceptions, otherwise 500.
  # Can be used by load balancers and uptime monitors to verify that the app is live.
  get "up" => "rails/health#show", as: :rails_health_check

  # D-05: locale and currency are URL path segments, matching the reference
  # site's /new/en/ils/donation-targets/159183.
  #
  # The two lists are written out as literals rather than derived from
  # CampaignContent::LOCALES and CurrencyEnum::CURRENCIES, because routes are
  # drawn before those constants are guaranteed to be loaded. They cannot drift
  # silently: spec/requests/campaign_show_spec.rb walks both model constants and
  # asserts every combination still routes here, and
  # spec/requests/campaign_routing_spec.rb asserts that anything outside them is
  # redirected rather than served.
  scope ":locale/:currency", constraints: { locale: /(?:en|he)/, currency: /(?:ils|usd|cad|gbp)/ } do
    get "campaigns/:slug", to: "campaigns#show", as: :campaign

    # The two-step donation modal (D-06). It is *routed* rather than held in
    # client state, which is what the reference does and what makes each step a
    # place: the back button steps back, a reload reopens the modal where it
    # was, and a validation failure has a URL to redirect to.
    #
    # Both steps render the campaign page itself — the same component, with the
    # step echoed back as a prop. The modal is an overlay on that page, not a
    # page of its own, so giving it its own Inertia component would mean
    # rebuilding the campaign behind it on every step change. Instead the client
    # visits these URLs asking for `donationStep` alone, which is a partial
    # reload of one plain string.
    get "campaigns/:slug/donate/:step", to: "campaigns#show", as: :campaign_donate,
        constraints: { step: /(?:amount|details)/ }

    # Submitting step 2. Creates the pending donation — or the plan and all its
    # installments — and hands it to the worker (D-03, D-08).
    post "campaigns/:slug/donations", to: "donations#create", as: :campaign_donations
  end

  # Anything that names a campaign without a usable locale/currency pair — a
  # missing segment, a mistyped one, an upper-case one — is normalised and
  # redirected to the canonical URL rather than 404ed (D-05).
  get "campaigns/:slug", to: "campaigns#resolve"
  get ":locale/campaigns/:slug", to: "campaigns#resolve"
  get ":locale/:currency/campaigns/:slug", to: "campaigns#resolve"

  # The bare hostname must resolve to something — Phase 8 deploys to a domain
  # root and a 404 there would look broken. It redirects to the seeded campaign
  # at the default locale and currency; it is never a page of its own.
  root to: "campaigns#default"
end
