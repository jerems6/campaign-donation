# frozen_string_literal: true

# Flips `Rails.application.config.x` values for the length of a block and puts
# them back afterwards, so a spec can prove what happens on a deployment
# configured differently from the test one — D-08's "the param is ignored when
# `allow_payment_outcome_override` is off" being the case that matters.
module ConfigHelpers
  def with_x_config(**overrides)
    x = Rails.application.config.x
    previous = overrides.keys.index_with { |key| x.public_send(key) }

    overrides.each { |key, value| x.public_send(:"#{key}=", value) }
    yield
  ensure
    previous.each { |key, value| x.public_send(:"#{key}=", value) }
  end
end

RSpec.configure do |config|
  config.include ConfigHelpers
end
