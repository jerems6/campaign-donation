# frozen_string_literal: true

# `create`/`build` without the FactoryBot:: prefix. Phase 1 adds the factories
# themselves (spec/factories).
RSpec.configure do |config|
  config.include FactoryBot::Syntax::Methods
end
