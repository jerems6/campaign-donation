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
the app. Cover images, and every asset the application itself ships — fonts included — are
**local**: no external host may serve anything the page's own chrome depends on.

**One stated exception, decided 2026-07-26 (Phase 5): the three images embedded in the seeded
rich bodies stay hotlinked to `jgive.com`.** Five `<img>` tags across the two locale bodies,
resolving to three distinct blobs. This was recorded as an open violation from Phase 1 to Phase 4
and is now closed as a decision rather than fixed as a defect, for three reasons. JGive granted
permission to reproduce the application and reuse its assets, so the request is authorised rather
than a hotlink taken without leave. The signed blob URLs carry `"exp":null`, so they do not expire
and cannot rot the way a temporary signed URL would. And the bodies are **authored content** — the
one thing in this app a human wrote rather than the app generating — so the honest reproduction is
the markup as authored, not a rewritten copy of it. Editing the seeds to re-host them would change
the campaign's own text to satisfy a rule about the application's assets.

The exception is exactly this wide: **these three images, inside `campaign_contents.body`, and
nothing else.** Cover images, fonts, icons and every future asset remain local Active Storage
attachments or repo files. A body image added later gets no such licence by precedent; if this
campaign's copy is ever re-authored, the replacement images are local. The cost is stated rather
than hidden: if JGive stops serving those three files, three figures inside the About-the-Project
text render broken and the rest of the page is unaffected.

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

### D-11a Progress bar and hero carousel — extracted 2026-07-26 (Phase 5)

The two pieces D-11 named but never measured. Read out of the reference site's own stylesheet
and bundle (`client/static/css/main.*.css`, `client/static/js/main.*.js`) rather than eyeballed,
so the numbers are the site's, not an approximation of them.

**The palette is MUI theme variables, and the greens in D-11 are two entries in it.** The bar's
colours are stated as `var(--mui-palette-*)`, which resolve to:

```
success main   #008043   = D-11's "green dark"  — progress fill, donor-count figure
success light  #14AE5C   = D-11's "green mid"   — percent and goal figures
secondary main #C300F4   = D-11's brand magenta — carousel dots, active tab
primary main   #191919   black — body copy, and the *label* text around the green figures
grey 100/300/400/500/600/700/800/900
               #F5F5F5 #E0E0E0 #C4C4C4 #B1B1B1 #858585 #666666 #505050 #262626
```

A detail D-11 flattened: in the progress block the **label is black and only the figure is
green**. "12% funded" is `#191919` with `12%` in `#14AE5C`; "1,234 donors" is `#191919` with the
count in `#008043`. The 26px/700 applies to the whole line.

**Progress bar — an SVG line, not a div.**

```
track   stroke #B1B1B1 (grey 500), stroke-linecap round
fill    stroke #008043 (success main), stroke-linecap round
width   20px desktop ("thick"), 9px for the "thin" variant
svg height  60px desktop, 40px at ≤575px
geometry    inset = height/2 + 10; track runs x=inset … x=width-inset
            fill  runs x=inset … x=inset + percent × (width - height - 20)
marker  a square image of side = svg height, x = percent × (width - height - 20), y = 0
```

The wrapper bleeds past its column — `margin: 0 -30px`, `width: calc(100% + 60px)` — which is
what lets the round caps sit outside the text block rather than inside it. Both the fill and the
marker are animated in: the fill by `stroke-dasharray`/`stroke-dashoffset` over **4.5s linear**,
the marker by a **1.5s fade beginning at 2s**, so the heart arrives while the bar is still
filling. The marker is the per-campaign `accent_color` heart.

**Hero carousel — react-slick, one slide at a time, dots only.**

```
slidesToShow 1   slidesToScroll 1
autoplay true, autoplaySpeed 6000ms, transition speed 1000ms
infinite true
arrows false — dots are the only control
rtl when locale is he (Phase 7 owns that)
slide height 27.083vw desktop, 65.625vw at ≤575px; the image fills it 100% × 100%
dots 11px circles (9px on mobile), 1px solid #C300F4 on transparent;
     the active dot is filled #C300F4; 3px apart, below the image
```

The reference reverses its banner-image array before rendering. That is a quirk of how JGive
orders the records, not a design rule, and is not reproduced — this app renders `coverImages` in
the order the payload states.

**Font.** Simona is JGive's own webfont, served from their bundle in five weights
(300/400/500/800/900) with a Masada 800 display face. The five Simona `.woff` files are committed
to `app/frontend/fonts/` and declared with local `@font-face` rules, under the same reuse
permission as the campaign imagery — an application asset, so D-10's local-hosting rule applies
and it is **not** hotlinked. There is no 700 face; a `font-weight: 700` request resolves to the
800 Bold by CSS font matching, which is why D-11's tokens read 700 while the files say 800. If the
reuse permission is ever read more narrowly than the maintainer reads it now, deleting those five
files and dropping to the fallback stack is a one-file change.

---

## D-12 Deployment

- Target: EC2, `ubuntu-resolute-26.04-amd64-server-20260604` (amd64).
- Kamal 2. MySQL and Redis run as Kamal accessories on the **same box**.
- Docker must be installed on the host; Kamal handles the rest.
- Domain: DuckDNS. TLS via Kamal's built-in proxy (Let's Encrypt).
- Deploy runs `db:seed` so the demo campaign exists.
- Repo is **public** — no secrets committed. Kamal secrets via `.kamal/secrets` sourced from
  env, `master.key` never committed.

### D-12a Settled while building the deploy — 2026-07-27 (Phase 8)

`rails new` ran with `--skip-kamal --skip-docker`, so `Dockerfile`, `.dockerignore`,
`config/deploy.yml`, `.kamal/secrets` and `bin/docker-entrypoint` are all written by hand. The
runbook is `docs/DEPLOY.md`. What follows is the part that is decision rather than mechanics.

**Sidekiq is a second role, not an option.** `ProcessDonationJob` is what moves a donation
`pending → paid` (D-03, D-08) and only paid donations reach the progress bar, the donor count and
the card list (D-13). A web-only deploy accepts a donation and then shows nothing, which reads as a
broken page rather than a missing process. The role runs the same image with
`bundle exec sidekiq`, and it is also the only place `sidekiq-cron` registers
`FetchExchangeRatesJob` — `config/initializers/sidekiq.rb` installs the schedule in
`Sidekiq.configure_server` alone (D-04).

**Three volumes, and each one is the difference between a demo and a reset.** MySQL and Redis are
accessories, and an accessory without a volume keeps its data inside its container: any redeploy
drops it. Seeds are idempotent so the campaign returns; a donation made during a demo does not.
The third is `storage/`. Active Storage is on the local disk service because D-10 requires
application assets to be served locally, so the seeded cover images are bytes on that disk — and
`db:seed` does **not** repair their loss, because seeds key blobs on filename plus checksum and
skip an image that is already attached. The records outlive the bytes, and the page serves broken
images. **The storage volume belongs to both roles**, which is not visible in this app's code:
nothing written here enqueues a job that touches a blob, but Active Storage enqueues
`ActiveStorage::AnalyzeJob` itself on every attach, and that job runs in the worker.

**`db:prepare` and `db:seed` run from `bin/docker-entrypoint`, not from a Kamal hook**, and only
for the web command. The entrypoint works on the first deploy, when there is no prior container
for `kamal app exec --reuse` to attach to, and it completes before Puma binds its port, so the
proxy's `/up` healthcheck cannot pass against an app whose schema is not loaded. Guarding it to the
web command keeps two containers from racing to load one schema. Note `db:prepare` seeds a
database it has just created, so a first boot seeds twice — which is exactly the idempotency D-10
already requires and Phase 1 verified.

**The build platform is stated, not inferred.** `builder.arch: amd64`. The build host is an arm64
Mac and the target is amd64; without the line, build and push both succeed and the failure appears
on the host as `exec format error`, which reads like a broken entrypoint rather than a wrong CPU.

**`config.x.allow_payment_outcome_override` is TRUE on this deploy.** D-08 anticipated it and this
records it as settled. The demo needs to be able to show the failed branch of the payment
simulation, and `?payment_outcome=failed` is the only way to reach it; with the flag off the param
is ignored entirely and every charge succeeds. The blast radius is one simulated charge on an app
that processes no real money and holds no accounts (D-00). `config.x.deliver_dedication_emails`
stays **false** — there is no mail provider and no phase owns one (D-09) — and
`config/environments/production.rb` now also sets `action_mailer.perform_deliveries = false`, so
turning delivery on is deliberately two changes rather than one.

**Host, domain and registry user are read from the environment**, not written into
`config/deploy.yml`. The repo is public and a fork should be able to deploy elsewhere without
editing it. `.kamal/secrets` is committed and contains no values at all: every line reads from the
deploying shell. It also derives `DB_PASSWORD` from `MYSQL_ROOT_PASSWORD`, because the app and the
MySQL image name the same password differently and letting them drift is a silent outage.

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

**Offset pagination shifts by one when a donation reaches `paid` between two page requests, and
the payload says so.** `Donation.publicly_visible` tie-breaks on `id`, so two rows written in the
same microsecond cannot swap places *within* one query — but nothing stops the worker settling a
donation between the "Show more" click and its response, which pushes every later row down one
position and lands the last card of page 1 at the top of page 2. This is inherent to offset
pagination and is the right trade for a recent-donations feed; a cursor would fix it and the page
needs `totalCount` regardless.

Two things follow, and both are contract rather than implementation detail. **`totalCount` is on
every page of the feed, not just the first**, so a client that kept the previous value can see the
count move and knows the window shifted. And **`donations` is declared an Inertia merge prop that
appends at `donations.items` matched on `id`** — Inertia's client replaces a matching row in place
instead of appending a second copy of it, so the duplicate half of the shift cannot reach the DOM.
What neither mechanism recovers is the row that slid *off* the boundary in the other direction: it
is simply not in either page, and it appears on the next reload. Phase 6 should treat that as
known and stated, not as a bug to rediscover.

**The four expensive props are resolved lazily.** `campaign`, `progress`, `amountTiers` and
`donations` are lambdas, so a partial reload — which is what "Show more" sends — builds only the
prop it asked for and does not pay for the Action Text render, the progress aggregates or the tier
conversions. `locale` and `currency` stay plain values. This changes *when* a prop is built, never
what it contains, and the payload is asserted identical either way. Two consequences for later
phases: **no prop may depend on another having been evaluated**, and anything added to this
payload that costs a query or a render belongs in a lambda too.

**`availableLocales` and `availableCurrencies` are plain values, and deliberately so** (added
Phase 5, for the nav's combined `EN | ILS` control). They are the two frozen arrays
`LocalisedUrl::LOCALES` and `LocalisedUrl::CURRENCIES` — the same vocabulary the route
constraints and the URL normalisation are written against, so the nav cannot offer a segment the
router would redirect away from. Wrapping a frozen constant in a lambda would cost a Proc
allocation and an `instance_exec` to hand back an array that was already in memory, and would
imply an expense that is not there. The rule from the paragraph above is about props that cost a
query or a render; these cost neither. They carry codes only — `["en", "he"]` and
`["ILS", "USD", "CAD", "GBP"]` — because the language names and currency symbols the chips
display are presentation, and the server already owns the one place a currency symbol is
load-bearing: the `formatted` string on every amount.

---

## D-14 The write side — DECIDED 2026-07-27 (Phase 6)

What D-06 left to the phase that built the form, recorded here because the next
phases render it, translate it and deploy it.

**The modal is routed, and the routes render the campaign page.** `/donate/amount`
and `/donate/details` are `campaigns#show` with a `:step` segment, echoed back as
a `donationStep` prop; the modal is an overlay on that page and not a page of its
own. Giving it its own Inertia component would mean rebuilding the campaign
behind it on every step change. Stepping is `router.get(..., { only:
['donationStep'] })` — a partial reload of one string. What routing buys is not
tidiness: the back button steps back, a reload reopens the modal where it was,
and a validation failure has a URL for the server to redirect to.

**Validation errors round-trip because nothing round-trips.** Every step
navigation and the submit itself pass `preserveState`, so the modal is never
remounted and `useForm` keeps the whole form — step 1 included — across a failed
step 2. There is no second copy of the data on the server to lose. What the
server owes is a 303 back to the step-2 URL and an errors hash keyed by the names
the form renders, which is why `DonationSubmission` translates in both
directions: `donor_email` in, `donor.email` out.

**A submit is a plain visit, and must not carry `reset`.** D-13 says a new paid
donation shifts the feed's offset pagination by one, so the pages a donor had
already appended are stale the moment a submit succeeds. `reset: ['donations']`
looks like the way to say that and is wrong: Inertia's client treats any visit
carrying `only`, `except` or `reset` as a **partial reload** and sends the reset
keys as the `only` list, so the redirect comes back with `donations` alone — no
`flash`, no `donationStep`, and a modal that never closes. It is also
unnecessary. `mergeProps` is applied only to a partial reload; on a full visit the
incoming feed replaces the rendered one outright, which is the reset.

**`flash` is a shared prop, and the notice says what actually happened.** A
successful submit redirects to the campaign page, and the donation is
deliberately not on it: the row is created `pending` and only the worker's
transition puts it in the feed (D-03, D-08). The copy says "once the payment is
confirmed" rather than "your donation is on the page". **It does not promise
success**, and it cannot: settlement is asynchronous and there is no gateway
(D-00). `config.x.allow_payment_outcome_override` is **off in production** — it
is not set in `config/environments/production.rb` and defaults to false in
`config/application.rb` — so nothing user-facing may depend on the
`payment_outcome` param, and the form never sends one. A `failed` outcome is
therefore an absence: the card never appears. Telling a donor about it at submit
time would require a gateway this app does not have.

**The amount crosses as a string and `AmountInput` is the only thing that parses
it.** Integer arithmetic and a regular expression, no `to_f`, no `BigDecimal`, no
rounding — because rounding is the behaviour that must not happen. `"180.005"` is
not ₪180.01 and not ₪180; it is an amount this app cannot charge and the donor is
asked again. `"1,800"` is refused because a comma is a thousands separator in `en`
and a decimal separator in much of the world, and this app serves two locales and
four currencies with no basis for guessing. Whitespace is trimmed, because a
padded paste is not a different number. The client mirrors the same rules in
`app/frontend/lib/amount.ts` to disable Continue, and the server's parse is the
one that decides.

**One narrow exception to D-13's "every amount is formatted on the server".** The
recurring total — `× 12` → `Equals: ₪2,160` — updates as the donor types, and the
server has never seen the number, so `lib/amount.ts` mirrors `Money#format` for
that one string. The rules mirrored are the two the locale files state (symbol
first in `en`, symbol last with a space in `he`) plus "no minor units when there
are none". If the two ever diverge the server's is the true one: every figure
that is stored, charged or reported comes from it.

**`has_one :dedication` is declared `validate: true` on both owners.** `has_one`
does not validate its target by default — only `has_many` does — so a donation
built with an invalid dedication saved happily and dropped the dedication on the
floor. That is precisely the combination that must not happen: the donor asked
for a notification, the charge went through, and nothing was ever written to
notify from (D-09).

**One transaction, with `requires_new`.** The whole submission is a savepoint of
its own, so a `Donation`'s `after_create_commit` cannot hand a row to
`ProcessDonationJob` before the dedication exists — a fast worker would otherwise
reach `paid` with nothing to notify from. `requires_new` because without it a
raise unwinds to the caller without undoing anything an enclosing transaction had
written, which is invisible in production and very visible under
`use_transactional_fixtures`.

**`config.i18n.fallbacks` is on in every environment, not only production.** Rails
ships its own validation messages in `en` only (`rails-i18n` is not in the
Gemfile), and this is the first phase that shows a validation message to a donor
— on a `/he/` URL that printed I18n's "Translation missing. Options considered
were: …" paragraph into the field. `config/locales/he.yml` now carries the
messages this form can produce, marked for Phase 7 to review as the mailer copy
was; the fallback makes the *next* missing key read as English rather than as an
error report. Phase 7's i18n completeness spec is the thing that should catch a
gap — a fallback hides it from the donor, not from the suite.

**The form is `novalidate`.** The email and phone inputs keep their types so a
phone offers the right keyboard, but the browser's own validation is off: it
silently blocks the submit with a tooltip that varies by browser, and it would
mean two validators disagreeing about the same field. The server is the only
authority on whether a donation is valid.

