# frozen_string_literal: true

require "webmock/rspec"

# No spec touches the network, full stop — CI has no egress, and a suite whose
# result depends on a third party's uptime is not a test suite. The exchange-rate
# provider is stubbed against a recorded response (see
# spec/fixtures/exchange_rates/).
#
# Localhost stays open only because Capybara's headless-Chrome driver talks to
# chromedriver over 127.0.0.1; that is a local process, not egress.
WebMock.disable_net_connect!(allow_localhost: true)

# Helpers for stubbing the configured provider. Included everywhere so a spec
# never has to hand-build the URL the client will actually call.
module ExchangeRateApiStubs
  RATES_FIXTURE = Rails.root.join("spec/fixtures/exchange_rates/frankfurter_rates.json")

  # The exact request FrankfurterClient makes: one GET, base ILS, the three
  # non-base currencies. ILS is never requested.
  def stub_frankfurter_rates(body: recorded_frankfurter_body, status: 200)
    stub_request(:get, "#{Rails.application.config.x.exchange_rate_api_url}/v2/rates")
      .with(query: { base: "ILS", quotes: "USD,CAD,GBP" })
      .to_return(status: status, body: body, headers: { "Content-Type" => "application/json" })
  end

  def stub_frankfurter_failure(status: 503, body: "service unavailable")
    stub_frankfurter_rates(status: status, body: body)
  end

  def stub_frankfurter_timeout
    stub_request(:get, "#{Rails.application.config.x.exchange_rate_api_url}/v2/rates")
      .with(query: { base: "ILS", quotes: "USD,CAD,GBP" })
      .to_timeout
  end

  def recorded_frankfurter_body = RATES_FIXTURE.read

  def recorded_frankfurter_rates = JSON.parse(recorded_frankfurter_body)
end

RSpec.configure do |config|
  config.include ExchangeRateApiStubs
end
