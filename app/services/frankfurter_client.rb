# frozen_string_literal: true

require "net/http"

# The exchange-rate provider (D-04). Frankfurter publishes the ECB reference
# rates; the base URL is a config value (`config.x.exchange_rate_api_url`) so a
# deploy can point at a mirror without a code change.
#
# One request per refresh:
#
#   GET /v2/rates?base=ILS&quotes=USD,CAD,GBP
#   [{"date":"2026-07-26","base":"ILS","quote":"CAD","rate":0.45966}, ...]
#
# `rate` there is the *quote per one ILS* — the inverse of the `rate_to_ils` this
# app stores. Inverting is ExchangeRateService's convention, so it happens here,
# in BigDecimal, and the caller only ever sees rate_to_ils.
class FrankfurterClient
  # Anything the caller can treat as transient and retry.
  class FetchError < StandardError; end

  RATES_PATH = "/v2/rates"
  OPEN_TIMEOUT = 5
  READ_TIMEOUT = 10
  # decimal(18,8) is the column; rounding here makes the stored value
  # deterministic rather than leaving it to the adapter.
  RATE_SCALE = 8

  # Network and parse failures alike — all of them mean "no usable payload", and
  # all of them are worth one more try before giving up.
  TRANSPORT_ERRORS = [
    Timeout::Error, Errno::ECONNREFUSED, Errno::ECONNRESET, Errno::EHOSTUNREACH,
    SocketError, IOError, OpenSSL::SSL::SSLError, Net::HTTPBadResponse, Net::ProtocolError
  ].freeze

  def initialize(base_url: nil)
    @base_url = base_url || Rails.application.config.x.exchange_rate_api_url
  end

  attr_reader :base_url

  # => { "USD" => BigDecimal("3.0622244"), "CAD" => ..., "GBP" => ... }
  #
  # ILS is not requested and never appears in the result: it is the base, it is
  # fixed at 1, and asking the API about it would only invite a rate to be
  # written over the one value that must not move.
  def rate_to_ils_by_currency(quotes:, base: CurrencyEnum::BASE_CURRENCY)
    wanted = quotes.map { |c| Money.normalize_currency(c) } - [ Money.normalize_currency(base) ]
    return {} if wanted.empty?

    payload = get_json(rates_uri(base: base, quotes: wanted))
    invert(payload, wanted: wanted)
  end

  private

  def rates_uri(base:, quotes:)
    uri = URI.join(ensure_trailing_slash(base_url), RATES_PATH.delete_prefix("/"))
    uri.query = URI.encode_www_form(base: Money.normalize_currency(base), quotes: quotes.join(","))
    uri
  end

  def ensure_trailing_slash(url) = url.end_with?("/") ? url : "#{url}/"

  def get_json(uri)
    response = Net::HTTP.start(
      uri.host, uri.port,
      use_ssl: uri.scheme == "https", open_timeout: OPEN_TIMEOUT, read_timeout: READ_TIMEOUT
    ) { |http| http.request(Net::HTTP::Get.new(uri)) }

    unless response.is_a?(Net::HTTPSuccess)
      raise FetchError, "#{uri} returned #{response.code} #{response.message}"
    end

    JSON.parse(response.body)
  rescue JSON::ParserError => e
    raise FetchError, "#{uri} returned unparseable JSON: #{e.message}"
  rescue *TRANSPORT_ERRORS => e
    raise FetchError, "#{uri} failed: #{e.class}: #{e.message}"
  end

  # Every requested quote must be present and usable. A partial payload raises
  # rather than returning what it managed to read, so the caller can leave the
  # whole table alone instead of half-updating it.
  def invert(payload, wanted:)
    raise FetchError, "expected an array of rate objects, got #{payload.class}" unless payload.is_a?(Array)

    by_currency = payload.each_with_object({}) do |row, acc|
      next unless row.is_a?(Hash)

      quote = Money.normalize_currency(row["quote"])
      next unless wanted.include?(quote)

      acc[quote] = invert_rate(quote, row["rate"])
    end

    missing = wanted - by_currency.keys
    raise FetchError, "payload is missing rates for #{missing.join(', ')}" if missing.any?

    by_currency
  end

  def invert_rate(quote, raw)
    quote_per_ils = BigDecimal(raw.to_s)
    unless quote_per_ils.finite? && quote_per_ils.positive?
      raise FetchError, "#{quote} rate #{raw.inspect} is not a positive finite number"
    end

    (BigDecimal(1) / quote_per_ils).round(RATE_SCALE)
  rescue ArgumentError, TypeError
    raise FetchError, "#{quote} rate #{raw.inspect} is not a number"
  end
end
