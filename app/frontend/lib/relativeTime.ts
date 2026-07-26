/**
 * "about 2 hours ago" under a donation card.
 *
 * `Intl.RelativeTimeFormat` rather than a date library: it is in every browser
 * this app targets, it needs no bundle, and it already knows the plural rules
 * for both of D-05's locales — so `he` reads "לפני שעתיים" without this file
 * knowing anything about Hebrew. Phase 7 owns Hebrew presentation generally;
 * this much comes free and would be perverse to withhold.
 *
 * `numeric: "auto"` is what turns "1 day ago" into "yesterday", which is what
 * the reference site prints.
 *
 * The card's timestamp crosses as UTC ISO 8601 (`DonationSerializer`), so the
 * arithmetic is on absolute instants and the viewer's own clock decides what
 * "ago" means.
 */

const MINUTE = 60
const HOUR = 60 * MINUTE
const DAY = 24 * HOUR
const WEEK = 7 * DAY
const MONTH = 30 * DAY
const YEAR = 365 * DAY

// Ordered coarsest-last: the first threshold a difference falls under wins.
const UNITS: Array<[Intl.RelativeTimeFormatUnit, number]> = [
  ['second', 1],
  ['minute', MINUTE],
  ['hour', HOUR],
  ['day', DAY],
  ['week', WEEK],
  ['month', MONTH],
  ['year', YEAR],
]

export function relativeTime(iso: string, locale: string, now: number = Date.now()): string {
  const then = Date.parse(iso)
  if (Number.isNaN(then)) return ''

  const elapsedSeconds = (then - now) / 1000
  const magnitude = Math.abs(elapsedSeconds)

  // Walk to the largest unit that still has a whole number in it, so 90 minutes
  // reads "1 hour ago" rather than "90 minutes ago".
  let unit: Intl.RelativeTimeFormatUnit = 'second'
  let divisor = 1
  for (const [candidate, seconds] of UNITS) {
    if (magnitude >= seconds) {
      unit = candidate
      divisor = seconds
    }
  }

  const formatter = new Intl.RelativeTimeFormat(locale, { numeric: 'auto' })
  return formatter.format(Math.round(elapsedSeconds / divisor), unit)
}
