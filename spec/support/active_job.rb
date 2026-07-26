# frozen_string_literal: true

# `perform_enqueued_jobs` and friends, in the two places Phase 6 needs them.
#
# rspec-rails wires ActiveJob::TestHelper into `type: :job` only. Request and
# system specs need it too from here on, because a donation's whole life is
# "created pending, worker settles it" (D-08) — draining the queue *is* the
# second half of the behaviour under test, and in a system spec it is the
# stand-in for "and then Sidekiq came along".
RSpec.configure do |config|
  config.include ActiveJob::TestHelper, type: :request
  config.include ActiveJob::TestHelper, type: :system
end
