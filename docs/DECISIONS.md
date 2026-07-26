# DECISIONS.md

Frozen decisions for the campaign donation page. **Every Claude Code session reads this file
and `PHASES.md` before writing code.** If a decision here is wrong, change it here first — do
not work around it in code.

Reference application: `https://www.jgive.com/new/en/ils/donation-targets/159183`
(reproduction authorised by JGive for this home assignment; assets may be reused).

---

## D-00 Scope

**In scope:** campaign page (Project Info + Recent donations only), donation form, language
EN/HE, currencies ILS/USD/CAD/GBP, one-time + recurring 2–36 months, dedications, three
privacy modes, simulated payment worker, deployment.

**Out of scope:** real payment processing and payment-method selection, user accounts / login /
admin, Leaderboard / Teams / Non-Profit Info / Updates tabs, "Join as Participant", Round-up
(Igul Letova), tax receipts, share buttons, search, cart, production hardening.

---

## D-01 Stack

| Concern | Decision |
|---|---|
| Ruby | 4.0.6 via rbenv (`.ruby-version`) |
| Rails | pin `~> 8.1.0` — Rails 8.0 predates Ruby 4.0 |
| DB | MySQL 8 |
| Front end | Vue 3 + TypeScript, built with Vite (`vite_rails`), yarn |
| Page transport | Inertia.js (`inertia_rails`) |
| Jobs | Sidekiq on Redis, `retry: false` on the payment worker |
| Cache | Redis as `config.cache_store` — no bespoke caching layer |
| Rich text | Action Text; images via Active Storage |
| Tests | RSpec (model / request / system), factory_bot, shoulda-matchers, Capybara + headless Chrome. Vitest **not** used — Vue is covered by system specs |
| Deploy | Kamal 2 → single EC2 box, MySQL + Redis as Kamal accessories |

---

## D-02 Domain model

```
Campaign
  goal_ils_minor        integer   (goal is ILS-only)
  slug
  accent_color          (campaign-customisable, e.g. the orange heart marker)
  has_many :campaign_contents   # one per locale
  has_many :amount_tiers        # ordered
  has_many :donations
  has_many :recurring_plans

CampaignContent          # locale-scoped, unique on [campaign_id, locale]
  locale                 en | he
  title, subtitle
  body                   Action Text rich text (headings, lists, images, quotes)
  video_url
  has_many_attached :cover_images

AmountTier               # per campaign, ordered; drives the form preset buttons
  amount_ils_minor
  label_en, label_he     # "Plant a Tree of Life" / "Plant Two Trees"
  position

ExchangeRate
  currency               ILS | USD | CAD | GBP
  rate_to_ils            decimal
  fetched_at

RecurringPlan            # only for recurring donations
  campaign
  months                 2..36
  amount_minor, currency
  donor + privacy + comment + dedication  (see below)
  has_many :donations

Donation
  campaign
  recurring_plan         nullable — nil means one-time
  installment_number     nullable
  scheduled_on           date
  amount_minor, currency
  fx_rate_to_ils         snapshot at creation
  amount_ils_minor       snapshot at creation
  status                 pending | paid | failed
  comment                text, untranslated
  privacy                public_donation | name_only | amount_only
  donor_*                see D-06
  has_one :dedication

Dedication
  dedicatable            polymorphic — a Donation or a RecurringPlan
  dedication_type        honor | memory
  dedicatee_name         required
  recipient_name         optional, memory only
  recipient_email        required
  personal_message       optional
```

Money is stored in **minor units** (agorot/cents) as integers. Never floats.

**Dedications are polymorphic and never copied.** One `Dedication` belongs to one owner —
either a `Donation` (one-time) or a `RecurringPlan` (recurring) — enforced by a unique index on
`[dedicatable_type, dedicatable_id]`. A recurring donation's dedication lives on the **plan**:
its installments do **not** each get a copy, and anything that needs the dedication for an
installment reads it through `donation.recurring_plan.dedication`. One commitment is one
dedication **record** — but it is read once per paid installment, because that is when the D-09
notification fires.

**Donor fields are denormalised onto both `Donation` and `RecurringPlan`** — email, first and
last name, phone, the receipt block, plus `privacy` and `comment`. This duplication is
deliberate: a donation card must render from its own row, so the read side never has to load a
plan to find out who gave and how they want to be shown. It also means an installment is a
faithful record of what the donor supplied at submit time, even if the plan is later edited.
Recurring installments therefore **copy the donor fields** but **not the dedication**.

---

## D-03 Recurring donations — CONFIRMED 2026-07-26

Requirement as given: *one donation = one record; unpaid is not counted; at the end we have up
to 36 cards.*

**Model:** a `RecurringPlan` is the commitment; each monthly charge is its own `Donation` row.
A 36-month plan therefore yields up to 36 cards over its life.

**Mechanics:** on submit, create the plan **and all N installments at once** as `pending`, with
`scheduled_on` set monthly from today. The payment worker processes only installments where
`scheduled_on <= Date.current` — i.e. installment #1 today. This needs no scheduler,
demonstrates the 36-card behaviour, and is trivially testable with time travel.

Progress bar, donor count and cards all count **paid donations only**. A 36-month ₪180 plan
contributes ₪180 to the goal today, not ₪6,480.

---

## D-04 Currency

- Four currencies: `ILS`, `USD`, `CAD`, `GBP`. ILS is the base.
- Rates live in a **seeded `exchange_rates` table**, refreshed periodically from an external
  API by `FetchExchangeRatesJob` (Sidekiq + sidekiq-cron). Provider is a config value; the
  seeded rates are the fallback so the app works with no network.
- On donation creation, snapshot `fx_rate_to_ils` and `amount_ils_minor` onto the row. Later
  rate changes never alter historical donations.
- **A recurring plan is priced once.** The rate is looked up at plan creation and written onto
  every one of its installments, so month 30 credits the progress bar at the rate the donor
  committed at, not at that month's rate. The alternative — letting each installment snapshot its
  own rate when it is created — is the same number today, because D-03 creates all N rows in the
  same instant, and a different one the moment generation ever moves. This way the plan's price is
  a single fact. The plan itself has no FX column: with all N months on file the rows *are* the
  snapshot, and an `amount_ils_minor` on the plan would invite exactly the "₪6,480 today" reading
  D-03 rules out.
- **Favourite currency** (nav bar) only changes what the donor is charged in and the form
  defaults. It does **not** restate other people's donations.
- Donation cards always show the **original currency**, plus an ILS approximation when the
  original was not ILS — regardless of the viewer's favourite currency.
- Goal and progress bar are always ILS.

---

## D-05 Localisation

- Locales `en`, `he`. Locale and currency are **URL path segments**, matching jgive:
  `/:locale/:currency/campaigns/:slug`.
- **Full RTL** for Hebrew: `dir="rtl"`, mirrored layout, Hebrew numerals/date formatting.
- Campaign bodies are **separate rich texts per locale** (`CampaignContent`), not machine
  translation.
- Donor comments are stored and displayed as written — never translated.
- Language and currency are both settable from the nav bar dropdown (one control, as jgive
  does) and the currency also from the donation form.

---

## D-06 Donation form

Two steps, matching jgive's routed modal.

**Step 1 — `/donate/amount`.** Field names below are jgive's own, kept for fidelity:

| Field | Notes |
|---|---|
| `recurring` | radio `false` / `true` — One time / Recurring donation |
| `currency` | ILS / USD / CAD / GBP |
| `purposeAmount` | radio over the campaign's `AmountTier`s, plus `Other` (free amount) |
| period | recurring only — 2..36 months, shows `× ₪amount` → `Equals: ₪total` |
| comment | behind a "Write a comment" checkbox |
| `dedication.hasDedication` | checkbox reveals the block |
| `dedication.dedicationType` | `honor` / `memory` — **required** |
| `dedication.name` | Dedicatee's Name — **required** |
| `dedication.recipientName` | **only rendered for `memory`**, optional |
| `dedication.email` | Recipient's Email — **required** |
| `dedication.personalMessage` | optional |
| `privacy` | see D-07 |

**Step 2 — donor details.** Email, first name, last name, phone. Plus a checkbox:
*"I want a different name and ID number to appear on the receipt (for cases in which the
donation is funded by an individual or organization other than the logged-in donor)"* which
reveals name / company name, ID / company ID, and a foreign-entity checkbox.

**Payment-method selection is out of scope.** Submitting step 2 creates the `pending`
donation and enqueues the worker.

---

## D-07 Privacy — verified against the live form

Exactly three options, no anonymous mode, no placeholder name:

| Value | jgive label | Card renders |
|---|---|---|
| `public_donation` (default) | Public donation | name + amount |
| `name_only` | Name only | name, no amount |
| `amount_only` | Donation amount only | amount, no name |

Masking is applied **server-side in the serializer**. A hidden name must never reach the
browser payload. Comment and timestamp render in all three modes.

---

## D-08 Payment simulation

- `ProcessDonationJob`, `sidekiq_options retry: false`.
- `pending → paid` by default; `pending → failed` when the test override says so.
- **Failure is triggered by a query param** on the donate request, e.g.
  `?payment_outcome=failed`. Honoured **only** when `Rails.application.config.x.allow_payment_outcome_override`
  is true (dev/test, and enabled on the demo deploy). Ignored otherwise.
- Only `paid` donations appear on the campaign page and count toward progress and donor count.

---

## D-09 Dedication emails

No delivery. Build `DedicationMailer` with the templates and a `SendDedicationEmailJob` that
is enqueued but **no-ops behind a feature flag** (`config.x.deliver_dedication_emails = false`).
Specs assert the job is enqueued, not that mail was sent.

**When it fires — CONFIRMED 2026-07-26.** The notification is enqueued when a **paid donation
for the dedication's owner is recorded**: on `pending → paid` for a one-time donation, and on
**each installment reaching `paid`** for a recurring plan. Never on creation, and never on a
failed charge. A 36-month plan with a dedication therefore enqueues one notification per paid
month, reading the single dedication record through `donation.recurring_plan.dedication` (D-02)
each time. The trigger is the status transition itself, so nothing needs to be recorded on the
dedication to make this work — a donation that never reaches `paid` never notifies.

---

## D-10 Campaign authoring

No admin, no login. Campaigns are created by `db/seeds.rb`, which reproduces the Orange Garden
campaign: goal ₪5,000,000, EN + HE title / subtitle / body / cover images / video link, and the
five amount tiers (₪180, ₪260, ₪360, ₪1,800, ₪5,000) with their EN and HE labels.

Seeds must be idempotent — re-runnable without duplicating.

**Seed assets.** Campaign images live in `db/seeds/images/` and are committed to the repo. Seeds
key a blob on **filename plus checksum**: an unchanged file reuses its blob, so re-seeding is a
no-op; a file replaced on disk purges the stale blob and its attachments so the new bytes reach
the app. Every image the campaign renders — cover images **and every image inside a rich body** —
must be a **local Active Storage attachment**. No external hosts: a body must never `<img src>`
another site, so the page cannot break because someone else stopped serving a file.

---

## D-11 Design tokens — extracted from the live site

```
Font           Simona (300/400/500/800/900); Masada 800 for display
Brand magenta  #C300F4   links, active tab, tier text
Donate button  #D426FF   bg, white text, radius 24px, 15px/500
Green dark     #008043   raised amount (65px/700), donor count
Green mid      #14AE5C   percent funded + goal value (26px/700)
Body text      rgba(0,0,0,0.87) on #FFFFFF, 16px
Tier button    1px solid #E0E0E0, radius 5px, white bg, magenta text
Campaign title 32px/700
Section head   18px/700
Tabs           14px/500 — active #C300F4 w/ underline, inactive #000000
```

Progress bar: dark-green fill on a grey track, with a campaign-coloured heart marker at the
fill head (orange here — this is the per-campaign `accent_color`). For the Orange Garden
campaign `accent_color` is **`#F5811F`**, set by `db/seeds.rb`.

---

## D-12 Deployment

- Target: EC2, `ubuntu-resolute-26.04-amd64-server-20260604` (amd64).
- Kamal 2. MySQL and Redis run as Kamal accessories on the **same box**.
- Docker must be installed on the host; Kamal handles the rest.
- Domain: DuckDNS. TLS via Kamal's built-in proxy (Let's Encrypt).
- Deploy runs `db:seed` so the demo campaign exists.
- Repo is **public** — no secrets committed. Kamal secrets via `.kamal/secrets` sourced from
  env, `master.key` never committed.

---

## D-13 Read-side payload — DECIDED 2026-07-26 (Phase 4)

Questions D-04, D-05 and D-07 left open, settled while building the read side. Recorded here
rather than in code comments so the front-end phases build against a stated contract.

**Prop keys are camelCase** (`amountIls`, `donorCount`, `coverImages`), matching the field names
D-06 already records for the form. One convention across the whole client surface.

**Every amount crosses as `{ amountMinor, currency, formatted }`.** The string is formatted on
the server, because the rules are per currency *and* per locale (D-04, D-05) and live in the
locale files; the integer travels alongside so the front end can compare or sum without parsing
a string or reimplementing `Money` in JavaScript.

**Masking is absence.** A `name_only` card carries no `amount` key and an `amount_only` card no
`donorName` key — not a null, not an empty string (D-07). `amountIls` is masked with `amount`,
because it is the same fact in another currency. There is no `privacy` field in the payload:
which keys are present *is* the mode. `comment` and `createdAt` are present in all three.

**Donor count is donors, not donations** — `COUNT(DISTINCT donor_email)` over paid donations. A
recurring donor who has paid twelve months is one donor. `donor_email` is the only identity the
app has; there are no accounts (D-00).

**Percent funded rounds down and is not capped.** A campaign one agora short reports 99%, never a
100% it has not reached; an overfunded one reports its real number and the front end clamps the
bar's width. Integer arithmetic, no Float.

**Amount tiers carry both currencies** — the authored ILS figure and its equivalent in the
requested one. This is the only place the viewer's favourite currency changes a number on the
page, and it is the form default (D-04). It never reaches a donation card.

**Bad URLs redirect, they do not 404** (D-05). A campaign URL with a missing, mistyped or
upper-case locale/currency segment is normalised and redirected to the canonical one; an
unrecognised segment falls back to `en` / `ILS`. A currency with no exchange rate on file also
falls back to ILS rather than 500ing or quietly pricing at par. `/` redirects to the seeded
campaign at the default locale and currency, because Phase 8 deploys to a domain root. All of
these are **302, not 301** — they are corrections and defaults, not permanent canonical mappings,
and a cached 301 would outlive a change to the default campaign or the currency set.

**A campaign with no content in the requested locale falls back to the default locale's** and
reports which locale was actually rendered as `contentLocale`. Only a campaign with no content in
any locale is a 404.

**The four expensive props are resolved lazily.** `campaign`, `progress`, `amountTiers` and
`donations` are lambdas, so a partial reload — which is what "Show more" sends — builds only the
prop it asked for and does not pay for the Action Text render, the progress aggregates or the tier
conversions. `locale` and `currency` stay plain values. This changes *when* a prop is built, never
what it contains, and the payload is asserted identical either way. Two consequences for later
phases: **no prop may depend on another having been evaluated**, and anything added to this
payload that costs a query or a render belongs in a lambda too.
