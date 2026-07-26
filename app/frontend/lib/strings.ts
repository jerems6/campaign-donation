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

  // The donation form (D-06). The field labels are the reference's own wording,
  // including the long receipt sentence, which is quoted in D-06 in full.
  donationFormTitle: 'Donate to %{campaign}',
  stepOf: 'Step %{current} of %{total}',
  close: 'Close',
  back: 'Back',
  continue: 'Continue',
  submitDonation: 'Donate',
  submitting: 'Submitting…',

  frequencyLabel: 'Donation type',
  oneTime: 'One time',
  recurringDonation: 'Recurring donation',

  amountLabel: 'Choose an amount',
  otherAmount: 'Other',
  otherAmountPlaceholder: 'Enter an amount',
  currencyNote: 'Charged in %{currency}. Change it from the menu at the top of the page.',

  monthsLabel: 'Number of months',
  monthsTimes: '× %{amount}',
  equalsTotal: 'Equals: %{total}',
  monthlyNote: 'The first month is charged now; the remaining months are already scheduled.',

  writeComment: 'Write a comment',
  commentLabel: 'Your comment',

  hasDedication: 'Dedicate this donation',
  dedicationTypeLabel: 'Dedication type',
  dedicationHonor: 'In honour of',
  dedicationMemory: 'In memory of',
  dedicateeName: "Dedicatee's Name",
  recipientName: "Recipient's Name",
  recipientEmail: "Recipient's Email",
  personalMessage: 'Personal Message',

  privacyLabel: 'Privacy',
  privacyPublicDonation: 'Public donation',
  privacyNameOnly: 'Name only',
  privacyAmountOnly: 'Donation amount only',
  privacyNote: 'This is how your donation is shown to everyone, including you.',

  donorEmail: 'Email',
  donorFirstName: 'First Name',
  donorLastName: 'Last Name',
  donorPhone: 'Phone',

  receiptDiffers:
    'I want a different name and ID number to appear on the receipt (for cases in which the ' +
    'donation is funded by an individual or organization other than the logged-in donor)',
  receiptName: 'Name / Company Name',
  receiptIdNumber: 'ID / Company ID',
  receiptForeignEntity: 'The donor is a foreign entity',

  optional: 'optional',
  // Said before the donor commits, not only after. There is no payment gateway
  // in scope (D-00) and the row is created `pending` (D-08), so the card does
  // not appear in Recent donations until the worker settles it.
  pendingNote:
    'Your donation is recorded first and confirmed by the payment worker a moment later. It ' +
    'appears in Recent donations once that confirmation arrives.',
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
