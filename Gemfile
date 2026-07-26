source "https://rubygems.org"

# Rails 8.1 — pinned per DECISIONS.md D-01 (Rails 8.0 predates Ruby 4.0).
gem "rails", "~> 8.1.3"
# The modern asset pipeline for Rails [https://github.com/rails/propshaft]
gem "propshaft"
# Use mysql as the database for Active Record
gem "mysql2", "~> 0.5"
# Use the Puma web server [https://github.com/puma/puma]
gem "puma", ">= 5.0"

# Front end: Vite builds the Vue 3 + TypeScript bundle, Inertia is the page transport (D-01).
gem "vite_rails"
gem "inertia_rails"

# Background jobs and cache both run on Redis (D-01).
gem "sidekiq"
gem "redis", ">= 4.0.1"
# Schedules FetchExchangeRatesJob from config/schedule.yml (D-04).
gem "sidekiq-cron"

# Windows does not include zoneinfo files, so bundle the tzinfo-data gem
gem "tzinfo-data", platforms: %i[ windows jruby ]

# Reduces boot times through caching; required in config/boot.rb
gem "bootsnap", require: false

# Add HTTP asset caching/compression and X-Sendfile acceleration to Puma [https://github.com/basecamp/thruster/]
gem "thruster", require: false

# Use Active Storage variants [https://guides.rubyonrails.org/active_storage_overview.html#transforming-images]
gem "image_processing", "~> 1.2"

group :development, :test do
  # See https://guides.rubyonrails.org/debugging_rails_applications.html#debugging-with-the-debug-gem
  gem "debug", platforms: %i[ mri windows ], require: "debug/prelude"

  gem "rspec-rails"
  gem "factory_bot_rails"
end

group :test do
  gem "shoulda-matchers"
  gem "capybara"
  gem "selenium-webdriver"
  # Real HTTP is switched off for the whole suite; the exchange-rate provider is
  # stubbed against a recorded fixture. CI has no egress.
  gem "webmock"
end

group :development do
  # Use console on exceptions pages [https://github.com/rails/web-console]
  gem "web-console"
  # Serves the Vite dev server alongside Rails from bin/dev.
  gem "foreman", require: false
end
