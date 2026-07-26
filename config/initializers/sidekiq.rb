# frozen_string_literal: true

# Sidekiq on Redis (DECISIONS.md D-01). REDIS_URL defaults to the Redis published
# by compose.yaml on host port 6380.
redis_url = ENV.fetch("REDIS_URL") { "redis://127.0.0.1:6380/0" }

Sidekiq.configure_server do |config|
  config.redis = { url: redis_url }

  # sidekiq-cron drives FetchExchangeRatesJob (D-04). Registered on the server
  # only, so the web process does not also install the schedule, and guarded so
  # a worker that cannot reach Redis at boot logs rather than dying.
  config.on(:startup) do
    schedule_file = Rails.root.join("config/schedule.yml")
    next unless schedule_file.exist?

    errors = Sidekiq::Cron::Job.load_from_hash!(YAML.load_file(schedule_file))
    Rails.logger.error("[sidekiq-cron] #{errors.join(', ')}") if errors.present?
  rescue StandardError => e
    Rails.logger.error("[sidekiq-cron] could not load #{schedule_file}: #{e.class}: #{e.message}")
  end
end

Sidekiq.configure_client do |config|
  config.redis = { url: redis_url }
end
