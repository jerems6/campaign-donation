export type FlashData = {
  notice?: string
  alert?: string
}

/**
 * Shared across every Inertia response (InertiaController). Empty on a normal
 * page load; carries a notice after a successful donate, because that redirect
 * lands on a page the new donation is deliberately not on yet (D-03, D-08).
 *
 * A partial reload does not carry it — Inertia filters shared props by `only`
 * along with the rest.
 */
export type SharedProps = {
  flash?: FlashData
}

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

/** D-07's three modes, and there is no fourth — no anonymous, no placeholder. */
export type Privacy = 'public_donation' | 'name_only' | 'amount_only'

export type DedicationType = 'honor' | 'memory'

/**
 * What step 2 submits, in jgive's own field names — D-06 keeps them for
 * fidelity, so `purposeAmount` rather than `amount` and `dedication.name`
 * rather than `dedicateeName`. The server translates them to column names in
 * `DonationSubmission`, and translates its validation errors back, so an error
 * arrives keyed by the field that is on screen.
 *
 * `purposeAmount` is a **string**, not a number, and that is the contract: the
 * donor types one, a tier button writes one, and the server parses it to integer
 * minor units without ever going through a float (`AmountInput`). Sending a
 * JavaScript number here would put the value through IEEE 754 before it ever
 * reached Ruby.
 *
 * `currency` carries what the URL already established (D-04, D-05). It is here
 * because D-06 lists it; the server ignores it and charges in the URL's
 * currency, because changing currency is a navigation.
 */
export type DonationFormData = {
  recurring: boolean
  currency: string
  purposeAmount: string
  months: number
  comment: string
  privacy: Privacy
  dedication: {
    hasDedication: boolean
    dedicationType: DedicationType
    name: string
    /** Only rendered — and only sent — for a `memory` dedication (D-06, D-02). */
    recipientName: string
    email: string
    personalMessage: string
  }
  donor: {
    email: string
    firstName: string
    lastName: string
    phone: string
  }
  receipt: {
    differs: boolean
    name: string
    idNumber: string
    foreignEntity: boolean
  }
}

/** Which step of the routed modal is open, or null for none (D-06). */
export type DonationStep = 'amount' | 'details' | null

export type CampaignPageProps = SharedProps & {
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
  /**
   * The `:step` route segment echoed back — the cheapest prop on the page, and
   * what makes the modal routed rather than client state (D-06). Stepping
   * between `amount` and `details` is a partial reload of this one string.
   */
  donationStep: DonationStep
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
