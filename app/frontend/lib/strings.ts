/**
 * The page's own chrome copy — the words this app writes, as opposed to the
 * words the campaign author or the donor wrote.
 *
 * It lives in the client, not in `config/locales/*.yml`, because the payload is
 * a fixed contract (D-13) and shipping a bag of translated UI strings through it
 * would mean changing the serializers for something the server never reads.
 * Everything the *server* has to phrase — every formatted amount, every mail —
 * is already in the Rails locale files, per currency and per locale (D-04).
 *
 * **Phase 7 owns `he`.** It is deliberately `Partial`, and `t()` falls back to
 * `en` key by key, so a `/he/` page today renders Hebrew content (which comes
 * from the payload and is already correct) inside English chrome rather than
 * inside blanks. The two entries `he` does carry are language endonyms — the
 * nav has to print `English` and `עברית` in both languages, in both directions,
 * because that is what a language switcher is. They are not translations.
 *
 * `dir="rtl"`, mirrored layout and Hebrew date formatting are all Phase 7.
 */

const en = {
  languageEnglish: 'English',
  languageHebrew: 'עברית',
  localizationMenu: 'Change language and currency',
  currencyHeading: 'Select currency for tax receipt purposes',
  done: 'Done',

  raisedLabel: 'raised',
  percentFunded: '%{percent}% funded',
  goalLabel: 'out of %{goal}',
  donorCount: '%{count} donors',
  donorCountOne: '%{count} donor',

  donate: 'Donate',
  presetsLabel: 'Suggested amounts',

  tabProjectInfo: 'Project Info',
  tabLeaderboard: 'Leaderboard',
  tabTeams: 'Teams',
  tabNonProfitInfo: 'Non-Profit Info',
  tabUpdates: 'Updates',
  tabUnavailable: 'Not part of this build',

  recentDonations: 'Recent donations',
  noDonations: 'No donations yet. Be the first.',
  showMore: 'Show more',
  showLess: 'Show less',
  loading: 'Loading…',

  watchVideo: 'Watch the campaign video',
  slideTo: 'Go to image %{number}',
}

export type StringKey = keyof typeof en

const he: Partial<Record<StringKey, string>> = {
  languageEnglish: 'English',
  languageHebrew: 'עברית',
}

const CATALOGUE: Record<string, Partial<Record<StringKey, string>>> = { en, he }

/**
 * `t('percentFunded', 'en', { percent: 12 })` → "12% funded".
 *
 * Interpolation is `%{name}`, matching Rails' own syntax so a key that later
 * moves into a locale file moves unchanged.
 */
export function t(
  key: StringKey,
  locale: string,
  values: Record<string, string | number> = {},
): string {
  const template = CATALOGUE[locale]?.[key] ?? en[key]

  return template.replace(/%\{(\w+)\}/g, (match, name: string) =>
    name in values ? String(values[name]) : match,
  )
}
