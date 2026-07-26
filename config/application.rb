require_relative "boot"

require "rails"
# Pick the frameworks you want:
require "active_model/railtie"
require "active_job/railtie"
require "active_record/railtie"
require "active_storage/engine"
require "action_controller/railtie"
require "action_mailer/railtie"
# require "action_mailbox/engine"
require "action_text/engine"
require "action_view/railtie"
require "action_cable/engine"
# require "rails/test_unit/railtie"

# Require the gems listed in Gemfile, including any gems
# you've limited to :test, :development, or :production.
Bundler.require(*Rails.groups)

module CampaignDonation
  class Application < Rails::Application
    # Initialize configuration defaults for originally generated Rails version.
    config.load_defaults 8.1

    # Please, add to the `ignore` list any other `lib` subdirectories that do
    # not contain `.rb` files, or that should not be reloaded or eager loaded.
    # Common ones are `templates`, `generators`, or `middleware`, for example.
    config.autoload_lib(ignore: %w[assets tasks])

    # Configuration for the application, engines, and railties goes here.
    #
    # These settings can be overridden in specific environments using the files
    # in config/environments, which are processed later.
    #
    # config.time_zone = "Central Time (US & Canada)"
    # config.eager_load_paths << Rails.root.join("extras")

    # Don't generate system test files.
    config.generators.system_tests = nil

    # Background jobs run on Sidekiq/Redis (D-01).
    config.active_job.queue_adapter = :sidekiq

    # Redis is also the cache store — no bespoke caching layer (D-01).
    config.cache_store = :redis_cache_store, { url: ENV.fetch("REDIS_URL") { "redis://127.0.0.1:6380/0" } }

    # EN and HE only (D-05). `he` is added here so Money#format and, later,
    # the locale URL segment can resolve it.
    config.i18n.available_locales = %i[en he]
    config.i18n.default_locale = :en

    # Every environment, not just production (Phase 6). Rails ships its own
    # validation messages in `en` only — `rails-i18n` is not in the Gemfile — and
    # the donation form is the first thing in this app that shows a validation
    # message to a donor. Without a fallback, a failure on a /he/ URL prints
    # I18n's "Translation missing. Options considered were: …" paragraph into the
    # field. config/locales/he.yml now carries the messages this form can
    # actually produce; this makes the *next* missing key read as English rather
    # than as an error report. Phase 7 owns the full Hebrew set and an i18n
    # completeness spec, which is the thing that should catch a gap — a fallback
    # hides it from the donor, not from the suite.
    config.i18n.fallbacks = true

    # The exchange-rate provider (D-04). Frankfurter by default; held as config
    # so a deploy can point at a mirror, and so specs can stub a fixed host.
    config.x.exchange_rate_api_url =
      ENV.fetch("EXCHANGE_RATE_API_URL") { "https://api.frankfurter.dev" }

    # D-08: whether the `payment_outcome` query param may force a charge to
    # fail. **Off by default** — the safe answer for anything that is not
    # deliberately a demo. `config/environments/development.rb` and `test.rb`
    # turn it on; the demo deploy sets the env var (D-08, D-12).
    config.x.allow_payment_outcome_override =
      ENV.fetch("ALLOW_PAYMENT_OUTCOME_OVERRIDE", "false") == "true"

    # D-09: dedication mail is built, addressed and enqueued, but never handed
    # to a delivery method. Nothing in scope sends real email to a real person.
    config.x.deliver_dedication_emails =
      ENV.fetch("DELIVER_DEDICATION_EMAILS", "false") == "true"
  end
end
