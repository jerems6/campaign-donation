require "active_support/core_ext/integer/time"

Rails.application.configure do
  # Settings specified here will take precedence over those in config/application.rb.

  # Code is not reloaded between requests.
  config.enable_reloading = false

  # Eager load code on boot for better performance and memory savings (ignored by Rake tasks).
  config.eager_load = true

  # Full error reports are disabled.
  config.consider_all_requests_local = false

  # Turn on fragment caching in view templates.
  config.action_controller.perform_caching = true

  # Cache assets for far-future expiry since they are all digest stamped.
  config.public_file_server.headers = { "cache-control" => "public, max-age=#{1.year.to_i}" }

  # Enable serving of images, stylesheets, and JavaScripts from an asset server.
  # config.asset_host = "http://assets.example.com"

  # Store uploaded files on the local file system (see config/storage.yml for options).
  #
  # This is deliberate rather than a leftover default (D-12). The only blobs in
  # this app are the seeded cover images, and D-10 requires every application
  # asset to be served locally. The consequence is that the disk is state:
  # `config/deploy.yml` mounts /rails/storage as a Kamal volume, without which
  # the images vanish on every deploy and the campaign page renders broken
  # `<img>` tags that `db:seed` will not repair — seeds skip an image that is
  # already attached, so the records outlive the bytes.
  config.active_storage.service = :local

  # Assume all access to the app is happening through a SSL-terminating reverse proxy.
  config.assume_ssl = true

  # Force all access to the app over SSL, use Strict-Transport-Security, and use secure cookies.
  config.force_ssl = true

  # Skip http-to-https redirect for the default health check endpoint.
  # config.ssl_options = { redirect: { exclude: ->(request) { request.path == "/up" } } }

  # Log to STDOUT with the current request id as a default log tag.
  config.log_tags = [ :request_id ]
  config.logger   = ActiveSupport::TaggedLogging.logger(STDOUT)

  # Change to "debug" to log everything (including potentially personally-identifiable information!).
  config.log_level = ENV.fetch("RAILS_LOG_LEVEL", "info")

  # Prevent health checks from clogging up the logs.
  config.silence_healthcheck_path = "/up"

  # Don't log any deprecations.
  config.active_support.report_deprecations = false

  # The cache store and the Active Job adapter are both set in
  # config/application.rb — Redis for both, per D-01 — because they are
  # properties of the application rather than of one environment, and the
  # deploy points them at the Kamal Redis accessory with REDIS_URL.

  # Mail is built and addressed, and then deliberately goes nowhere (D-09).
  #
  # There is no mail provider on this deploy and no phase owns one, so
  # `config.x.deliver_dedication_emails` is false (its default, set in
  # config/application.rb) and `SendDedicationEmailJob` logs the address it
  # would have written to instead of building a message. These three lines are
  # the second line of defence: if anything ever reaches Action Mailer anyway,
  # it must not try to open an SMTP connection to localhost:25 and must not
  # raise when that fails. Turning delivery on is therefore two changes, not
  # one — which is the point.
  config.action_mailer.perform_deliveries = false
  config.action_mailer.raise_delivery_errors = false

  # Host for URLs in mailer templates. Set from the deploy's own domain rather
  # than left at the generated example.com, so a link in a preview is at least
  # the right host.
  config.action_mailer.default_url_options = {
    host: ENV.fetch("APP_HOST") { "localhost" },
    protocol: "https"
  }

  # Enable locale fallbacks for I18n. Redundant since Phase 6 — config/
  # application.rb turns them on for every environment, because the donation
  # form's validation messages need them in development and test too — and kept
  # here because this is a generated default and removing it would read as a
  # deliberate opt-out.
  config.i18n.fallbacks = true

  # Do not dump schema after migrations.
  config.active_record.dump_schema_after_migration = false

  # Only use :id for inspections in production.
  config.active_record.attributes_for_inspect = [ :id ]

  # Enable DNS rebinding protection and other `Host` header attacks.
  # config.hosts = [
  #   "example.com",     # Allow requests from example.com
  #   /.*\.example\.com/ # Allow requests from subdomains like `www.example.com`
  # ]
  #
  # Skip DNS rebinding protection for the default health check endpoint.
  # config.host_authorization = { exclude: ->(request) { request.path == "/up" } }
end
