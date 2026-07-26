# frozen_string_literal: true

# Sidekiq on Redis (DECISIONS.md D-01). REDIS_URL defaults to the Redis published
# by compose.yaml on host port 6380.
redis_url = ENV.fetch("REDIS_URL") { "redis://127.0.0.1:6380/0" }

Sidekiq.configure_server do |config|
  config.redis = { url: redis_url }
end

Sidekiq.configure_client do |config|
  config.redis = { url: redis_url }
end
