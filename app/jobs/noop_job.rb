# frozen_string_literal: true

# Phase 0 smoke job: proves the Sidekiq/Redis round trip works end to end.
# Delete once a real worker exists (Phase 3 owns ProcessDonationJob, D-08).
class NoopJob < ApplicationJob
  queue_as :default

  def perform(note = "noop")
    Rails.logger.info("NoopJob performed: #{note}")
  end
end
