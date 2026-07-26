# frozen_string_literal: true

require 'rails_helper'

RSpec.describe NoopJob do
  it 'enqueues onto the Sidekiq default queue' do
    expect { described_class.perform_later('from spec') }
      .to have_enqueued_job(described_class).with('from spec').on_queue('default')
  end

  it 'performs without raising' do
    expect { described_class.perform_now('from spec') }.not_to raise_error
  end
end
