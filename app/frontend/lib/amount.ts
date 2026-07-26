/**
 * The client's half of the amount rules — and the only place in this app that
 * formats money without the server.
 *
 * Everything already on the page arrives pre-formatted (D-13: every amount
 * crosses as `{ amountMinor, currency, formatted }`, because the rules are per
 * currency *and* per locale and they live in the Rails locale files). That
 * covers every amount the server has seen. It cannot cover the one the donor is
 * still typing: `× 12 months` → `Equals ₪2,160` has to update as they type, and
 * the server has never been shown the number. So this file mirrors `Money#format`
 * for exactly that case, and for nothing else.
 *
 * The duplication is real and deliberately narrow. The rules mirrored are the
 * two the locale files state — symbol first in `en`, symbol last with a space in
 * `he` — plus "no minor units when there are none", so a whole amount reads
 * `₪180` and not `₪180.00`. If they ever diverge, the server's is the true one:
 * every figure that is stored, charged or reported comes from it, and the only
 * thing rendered from here is a preview of unsubmitted input.
 *
 * **Parsing is integer arithmetic, exactly as `AmountInput` does it**, and for
 * the same reason: `parseFloat("180.005") * 100` is 18000.499999999996, and
 * rounding that is how money gets corrupted. Nothing here calls `parseFloat`,
 * and `Number()` is only ever handed a string of digits.
 *
 * This is a convenience, not an authority. The server re-parses the string it is
 * sent and its answer is the one that gets charged; a client that disagreed
 * would only ever be wrong about what it drew, never about what was stored.
 */

/** Same shape as AmountInput's: digits, optionally a point and one or two more. */
const WELL_FORMED = /^\d+(?:\.\d{1,2})?$/

/** All four supported currencies divide into 100 (Money::SUBUNIT_FACTOR). */
const SUBUNIT_FACTOR = 100

const SYMBOLS: Record<string, string> = {
  ILS: '₪',
  USD: '$',
  CAD: 'C$',
  GBP: '£',
}

/**
 * A donor-typed amount as an integer count of minor units, or `null` when it is
 * not a well-formed positive amount. Whitespace is trimmed; everything else the
 * server rejects is rejected here too, so the button disables before the round
 * trip rather than after it.
 */
export function parseAmountMinor(raw: string): number | null {
  const text = raw.trim()
  if (!WELL_FORMED.test(text)) return null

  const [units, subunits = ''] = text.split('.')
  const minor = Number(units) * SUBUNIT_FACTOR + Number(subunits.padEnd(2, '0'))

  return minor > 0 ? minor : null
}

/**
 * Minor units back to the string the form field holds — how a tier button sets
 * the amount. Integer division and a padded remainder, never a division that
 * produces a fraction.
 */
export function amountMinorToInput(minor: number): string {
  const units = Math.trunc(minor / SUBUNIT_FACTOR)
  const subunits = minor % SUBUNIT_FACTOR

  return subunits === 0 ? String(units) : `${units}.${String(subunits).padStart(2, '0')}`
}

/** `formatMinor(216000, 'ILS', 'en')` → `₪2,160`. Mirrors Money#format. */
export function formatMinor(minor: number, currency: string, locale: string): string {
  const symbol = SYMBOLS[currency] ?? currency
  const negative = minor < 0
  const absolute = Math.abs(minor)
  const units = Math.trunc(absolute / SUBUNIT_FACTOR)
  const subunits = absolute % SUBUNIT_FACTOR

  let digits = String(units).replace(/\B(?=(\d{3})+(?!\d))/g, ',')
  if (subunits !== 0) digits += `.${String(subunits).padStart(2, '0')}`
  if (negative) digits = `-${digits}`

  return locale === 'he' ? `${digits} ${symbol}` : `${symbol}${digits}`
}
