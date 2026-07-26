# frozen_string_literal: true

require 'rails_helper'

# A guard on the guard. If someone loosens spec/support/webmock.rb, this fails
# before a spec starts silently depending on a third party's uptime — CI has no
# egress and would fail far less legibly.
RSpec.describe 'the suite touches no network' do
  it 'blocks an unstubbed outbound request' do
    expect { Net::HTTP.get(URI('https://api.frankfurter.dev/v2/rates')) }
      .to raise_error(WebMock::NetConnectNotAllowedError)
  end

  it 'blocks the provider even at the configured base URL' do
    expect { FrankfurterClient.new.rate_to_ils_by_currency(quotes: %w[USD]) }
      .to raise_error(WebMock::NetConnectNotAllowedError)
  end

  it 'leaves localhost open, because Capybara drives chromedriver over it' do
    expect(WebMock::Config.instance.allow_localhost).to be(true)
  end
end
