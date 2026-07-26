# frozen_string_literal: true

# `travel_to` / `freeze_time` everywhere. Phase 2 needs it to pin `fetched_at`;
# Phase 3 will need it for D-03's `scheduled_on <= Date.current` worker.
RSpec.configure do |config|
  config.include ActiveSupport::Testing::TimeHelpers
end
