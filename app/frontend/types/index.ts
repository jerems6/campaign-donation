export type FlashData = {
  notice?: string
  alert?: string
}

export type SharedProps = {}

/**
 * The prop payload built by CampaignPageSerializer. Keys are camelCase because
 * that is what D-06 records for the form field names, so the whole client
 * surface reads the same way.
 *
 * Note the optional fields on `DonationCard`: they are optional because the
 * server *omits* them under D-07's privacy modes, not because they are
 * sometimes empty. The missing key is the masking.
 */
export type Money = {
  amountMinor: number
  currency: string
  formatted: string
}

export type CoverImage = {
  id: number
  url: string
  filename: string
  contentType: string
}

export type CampaignContent = {
  slug: string
  accentColor: string
  /** The locale actually rendered, which falls back when the requested one is unwritten. */
  contentLocale: string
  title: string
  subtitle: string | null
  /** Action Text's own sanitised HTML, rendered on the server. */
  body: string
  videoUrl: string | null
  coverImages: CoverImage[]
}

export type Progress = {
  raised: Money
  goal: Money
  percent: number
  donorCount: number
}

export type AmountTier = {
  id: number
  position: number
  label: string
  /** The tier in the viewer's currency — the form default (D-04). */
  amount: Money
  /** The tier as authored. */
  amountIls: Money
}

export type DonationCard = {
  id: number
  createdAt: string
  comment: string | null
  /** Absent when the donor chose "Donation amount only" (D-07). */
  donorName?: string
  /** Absent when the donor chose "Name only" (D-07). */
  amount?: Money
  /** Absent when masked, and when the donation was already in ILS (D-04). */
  amountIls?: Money
}

export type DonationFeed = {
  items: DonationCard[]
  page: number
  perPage: number
  totalCount: number
  totalPages: number
  nextPage: number | null
}

export type CampaignPageProps = {
  locale: string
  currency: string
  /**
   * What the nav's combined `EN | ILS` control may offer: the locale and
   * currency segments the router accepts (D-13). Codes only — the language
   * names and currency symbols the chips print are presentation and live in
   * the client.
   */
  availableLocales: string[]
  availableCurrencies: string[]
  campaign: CampaignContent
  progress: Progress
  amountTiers: AmountTier[]
  /**
   * An Inertia merge prop appending at `items`, matched on `id`: a "Show more"
   * partial reload concatenates the next page onto the cards already rendered
   * and replaces a row it has seen before rather than duplicating it (D-13).
   */
  donations: DonationFeed
}
