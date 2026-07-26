/**
 * The one place this app builds a campaign URL.
 *
 * D-05 puts locale and currency in the path, and the route constraints spell
 * both lists out — so the nav must only ever offer a pair the router already
 * accepts, or the visitor gets a redirect instead of the page they clicked. The
 * codes come from `availableLocales` / `availableCurrencies`, which the server
 * derives from the same constants the constraints were copied from (D-13).
 *
 * Note the case split, which is the one thing easy to get wrong here: the locale
 * is lower case everywhere, while the currency is the ISO code in the payload
 * (`ILS`) and lower case in the URL (`ils`). `LocalisedUrl` does the same
 * conversion on the way in.
 */
export function campaignPath(locale: string, currency: string, slug: string): string {
  return `/${locale}/${currency.toLowerCase()}/campaigns/${slug}`
}
