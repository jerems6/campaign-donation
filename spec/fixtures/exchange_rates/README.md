# Recorded provider responses

`frankfurter_rates.json` is a **real, unedited** response, recorded on
2026-07-26 from:

```
GET https://api.frankfurter.dev/v2/rates?base=ILS&quotes=USD,CAD,GBP
```

It exists so the suite can assert against the provider's actual payload shape —
an array of `{date, base, quote, rate}` objects where `rate` is the *quote per
one ILS*, i.e. the inverse of the `rate_to_ils` this app stores — without any
spec touching the network. `spec/support/webmock.rb` disables real HTTP for the
whole suite, and CI has no egress.

Note the `date` field: it is the ECB publication date and lags over weekends and
ECB holidays, which is exactly why `FetchExchangeRatesJob` stamps `fetched_at`
with the fetch time and ignores it.

To re-record, run the curl above and overwrite the file. The inverted values the
specs assert (USD 3.0622244, CAD 2.17552104, GBP 4.08580184) are derived from
this file's numbers and would need updating with it.
