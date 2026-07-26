# frozen_string_literal: true

# The suite's default queue adapter is Active Job's `:test` (config/environments/
# test.rb), which is what `have_enqueued_job` reads. It is a good default, but it
# stops one layer short of what D-08 actually promises: `retry: false` is a
# *Sidekiq* option, and the `:test` adapter never builds a Sidekiq payload, so a
# spec running against it cannot tell whether the setting reaches Redis or was
# quietly ignored.
#
# Tag an example group `:sidekiq` to run it against the real Sidekiq adapter with
# `Sidekiq::Testing.fake!`. Enqueuing then goes through Sidekiq's own client —
# normalisation, `sidekiq_options` merging and JSON argument serialisation
# included — and stops just short of Redis, landing in `Sidekiq::Job.jobs`. What
# those specs assert is the payload Sidekiq would really have pushed.
#
# Fake mode is set globally, and without a block: the block form sets a
# *thread-local* mode that `Sidekiq::Testing.inline! { }` would then refuse to
# nest inside. Global here, per-example override still available.
Sidekiq.testing!(:fake)

# Building the (never-connected) client pool logs at info. Nothing here needs it.
Sidekiq.logger.level = Logger::WARN

module SidekiqTestingHelpers
  # Every Sidekiq payload enqueued so far, newest last, with the Active Job
  # wrapper unpacked: `job_class` is the Active Job class, `arguments` its
  # deserialised arguments, and `payload` the raw pushed hash — which is where
  # `retry` and `queue` live.
  def enqueued_sidekiq_jobs
    Sidekiq::Job.jobs.map do |payload|
      job = payload.fetch('args').first

      {
        job_class: payload['wrapped'] || payload['class'],
        arguments: ActiveJob::Arguments.deserialize(job['arguments']),
        queue: payload['queue'],
        retry: payload['retry'],
        payload: payload
      }
    end
  end

  def enqueued_sidekiq_jobs_for(job_class)
    enqueued_sidekiq_jobs.select { |job| job[:job_class] == job_class.name }
  end

  # Runs everything on the queue, including anything those jobs enqueue in turn,
  # until nothing is left. This is what "the worker came along" looks like.
  def drain_sidekiq_jobs
    Sidekiq::Job.drain_all
  end

  def clear_sidekiq_jobs
    Sidekiq::Job.clear_all
  end
end

RSpec.configure do |config|
  config.include SidekiqTestingHelpers, :sidekiq

  config.around(:each, :sidekiq) do |example|
    previous_adapter = ActiveJob::Base.queue_adapter

    begin
      ActiveJob::Base.queue_adapter = :sidekiq
      Sidekiq::Job.clear_all
      example.run
    ensure
      ActiveJob::Base.queue_adapter = previous_adapter
      Sidekiq::Job.clear_all
    end
  end
end
