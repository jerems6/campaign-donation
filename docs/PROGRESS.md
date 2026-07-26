# PROGRESS.md

One entry per phase, appended at the end of the session that completed it.

---

## Phase 0 — Bootstrap (complete)

**What exists.** A Rails 8.1.3 app on Ruby 4.0.6 with MySQL 8 (`mysql2`), generated with
`--skip-test`, `--skip-solid`, `--skip-kamal`, `--skip-docker` and `--skip-ci` so nothing
competes with the choices in D-01. The front end is Vue 3 + TypeScript built by Vite through
`vite_rails`, with Inertia (`inertia_rails`) as the page transport; `yarn` is the package
manager. `bin/dev` runs three processes from `Procfile.dev` — Puma on port 3000, the Vite dev
server on 3036, and a Sidekiq worker — and the root URL renders `app/frontend/pages/
Placeholder.vue` via `PagesController#placeholder`. Sidekiq and the Rails cache store both point
at Redis (`REDIS_URL`, `config.cache_store = :redis_cache_store`), and `NoopJob` has been
enqueued and drained by a live worker. `compose.yaml` runs MySQL 8 and Redis for local
development; both publish on **non-default host ports (3307 and 6380)** so they cannot collide
with a MySQL or Redis already installed on the machine, and `config/database.yml` plus
`REDIS_URL` default to those ports. Everything connection-related reads from the environment
(`DB_HOST`, `DB_PORT`, `DB_USERNAME`, `DB_PASSWORD`, `DB_NAME`, `REDIS_URL`), which is how CI
and, later, Kamal will point the app elsewhere. `.github/workflows/ci.yml` boots MySQL and Redis
service containers, type checks, builds assets and runs `bundle exec rspec`. `README.md` has the
exact setup steps.

**Test setup Phase 1 inherits.** RSpec with `infer_spec_type_from_file_location!`, so
`spec/models`, `spec/requests`, `spec/system` and `spec/jobs` get their types for free.
`spec/support/` is auto-loaded and already configures factory_bot (`FactoryBot::Syntax::Methods`
included — write factories in `spec/factories`), shoulda-matchers (rspec + rails), and a
`:headless_chrome` Capybara driver applied to every `type: :system` spec. `inertia_rails/rspec`
is required in `rails_helper`, giving request specs the `inertia` helper with the
`render_component`, `have_props`, `have_exact_props` and `have_no_prop` matchers — the last of
which is exactly what Phase 4 needs to assert that a masked donor name is *absent* from the
payload (D-07). Note that `config.always_include_errors_hash` is on, so every Inertia payload
carries an `errors` key; `have_exact_props` assertions must include it. The test environment
uses the `:test` Active Job adapter (so `have_enqueued_job` works) and a `:null_store` cache,
both overriding the Sidekiq/Redis defaults set in `config/application.rb`.

**Current suite:** 4 examples, 0 failures — one request spec asserting the Inertia component and
props, one Capybara system spec asserting the Vue-rendered text, and two `NoopJob` specs.
`yarn typecheck` and `yarn build` both pass.

**What Phase 1 can rely on.** A booting app with a working DB connection. Action Text and Active
Storage are **installed and migrated** (pulled forward from Phase 1 at the maintainer's
request), so `db/schema.rb` holds `action_text_rich_texts`, `active_storage_blobs`,
`active_storage_attachments` and `active_storage_variant_records`, and `has_rich_text` /
`has_many_attached` work out of the box for `CampaignContent`. Run `bin/rails db:prepare` after
adding further migrations. There are no models, no factories and no seeds yet.

**Deliberately not built (later phases own these):** any domain model or migration (Phase 1),
currency handling (Phase 2), `ProcessDonationJob` and the payment-outcome config flag (Phase 3),
the real `/:locale/:currency/campaigns/:slug` route and serializers (Phase 4), all styling and
design tokens (Phase 5), Kamal and the Dockerfile (Phase 8).

**Scaffolding to delete when superseded:** `PagesController`, the `root` route,
`app/frontend/pages/Placeholder.vue`, `NoopJob` and its spec. `InertiaController` is worth
keeping — it is the installer's convention for `inertia_share`, and Phase 4 will want it.

**Two gotchas for whoever works here next.**
- `bin/rails action_text:install` re-invokes the `rspec:install` generator, which silently
  **overwrites `spec/rails_helper.rb`** with the stock version — wiping the support glob,
  `inertia_rails/rspec` and `infer_spec_type_from_file_location!`. It was restored from git
  after the install. Check that file after running any generator that touches the test framework.
- The Action Text install also added `trix` and `@rails/actiontext` to `package.json`. They are
  deliberately **not imported** in `app/frontend/entrypoints/inertia.ts`: the Trix editor is
  only needed for authoring rich text, and D-10 puts campaign authoring in `db/seeds.rb` with no
  admin UI. Rendering seeded rich text needs no client JS. Import them only if an editor ever
  appears.

**Open items.** None blocking. D-03 was confirmed on 2026-07-26 and `docs/DECISIONS.md` now
records it as settled: a `RecurringPlan` holds the commitment, all N installments are created
`pending` up front with monthly `scheduled_on` dates, and the worker processes only those with
`scheduled_on <= Date.current` — so a ₪180 × 36 plan adds ₪180 to the progress bar today, not
₪6,480. Phase 1 is unblocked.

---

## Phase 1 — Domain model (complete)

**What exists.** Seven migrations and seven models covering all of D-02: `Campaign`,
`CampaignContent`, `AmountTier`, `ExchangeRate`, `RecurringPlan`, `Donation` and `Dedication`.
Action Text and Active Storage were already installed and migrated in Phase 0, so
`CampaignContent` uses `has_rich_text :body` and `has_many_attached :cover_images` directly.
**All money is integer minor units** (`bigint`); the only decimals in the schema are
`fx_rate_to_ils` and `rate_to_ils`, both `decimal(18,8)` — there is no float anywhere.

**Shape worth knowing before Phase 2/3 touches it.** Enums are string-backed with lowercase keys,
so predicates and scopes read like Ruby while the column holds the canonical value:
`currency` → `ILS|USD|CAD|GBP` (`CurrencyEnum::CURRENCIES`, included by `Donation`,
`RecurringPlan` and `ExchangeRate`), `status` → `pending|paid|failed`, `privacy` →
`public_donation|name_only|amount_only` (`DonorDetails::PRIVACIES`), `locale` → `en|he`,
`dedication_type` → `honor|memory`. Every enum uses `validate: true`, so an unknown value makes
the record invalid rather than raising. One consequence to remember: `pluck(:currency)` casts
through the enum and returns `"ils"`, while the column itself holds `"ILS"` — the seeds spec
asserts both.

Two concerns carry what Donation and RecurringPlan share: `CurrencyEnum` (the four currencies,
`BASE_CURRENCY`) and `DonorDetails` (D-06 step-2 donor fields, the receipt-name block that
becomes required when `donor_receipt_name_differs`, the `privacy` enum, email/name normalisation,
and the `show_donor_name?` / `show_amount?` predicates Phase 4's serializer should mask with).
Donor details are duplicated onto each installment rather than read through the plan, so a
donation row renders without loading anything else.

`Dedication` is **polymorphic** (`dedicatable`), because D-02 hangs one off both a `Donation` and
a `RecurringPlan`; a unique index enforces one per owner and `dedicatable_type` is restricted to
those two classes. D-02 now records the rule explicitly: a recurring dedication stays on the plan
and is **never copied onto the installments**, so Phase 3's generator must not create one per
month and readers go through `donation.recurring_plan.dedication`. Donor fields are the opposite
case — deliberately denormalised onto both models so a card renders from its own row.
`recipient_name` is rejected outright on an `honor` dedication — the form does not render the
field for it (D-06) — and a blank submitted value normalises to `nil` instead of failing.

Recurring structure per D-03 is **schema only**: `RecurringPlan` validates `months` in 2..36 and
exposes `total_amount_minor`; `Donation#recurring?` is "has a plan", `installment_number` is
required inside a plan and forbidden outside one, unique per plan, and cannot exceed the plan's
`months`. A plan from another campaign is rejected. **Phase 3 still owns generating the
installments and the job that processes them** — nothing here creates rows or knows what is due.

Scopes: `Donation.paid` (the enum's own) and `Donation.publicly_visible`, which is `paid` ordered
newest-first. Privacy mode does **not** affect visibility — all three modes appear, masking is
Phase 4's server-side job (D-07). `Campaign#amount_tiers` is ordered by `position`, and
`Campaign#to_param` is the slug, ready for `/:locale/:currency/campaigns/:slug`.

**Seeds.** `db/seeds.rb` reproduces the Orange Garden campaign (slug `orange-garden`, goal
₪5,000,000, accent `#F5811F`) with EN and HE title, subtitle, video link and rich body, the cover
images in `db/seeds/images/`, and the five tiers ₪180 / ₪260 / ₪360 / ₪1,800 / ₪5,000 with both
labels. **The copy, the tier labels and the images are the real JGive ones**, supplied by the
maintainer — the campaign's own About-the-Project markup in English and Hebrew, complete with
headings, lists, quotes, figures and the Bibas-family imagery. It also seeds the four D-04
fallback exchange rates, and deliberately **only writes a rate row when it does not already
exist**, so a deploy's `db:seed` cannot push a rate `FetchExchangeRatesJob` has refreshed back to
a stale fallback. Verified from an empty database: `db:seed` twice leaves 1 campaign, 2 contents,
5 tiers, 4 rates, 2 blobs, 4 attachments. The file uses only locals and lambdas, no constants, so
the seeds spec can `load` it repeatedly in one process.

Idempotency comes from find-or-initialize on natural keys (slug, locale, position), from
attaching only the cover images that are missing rather than purge-and-reattach, and from keying
blobs on **filename plus checksum**: an unchanged image file reuses its blob, so re-seeding is a
no-op, while an image *replaced on disk* purges the stale blob and its attachments so the new
bytes actually reach the app. Matching on filename alone silently served the old image for ever —
that is worth remembering if Phase 8 ever swaps an asset on the deployed box.

**One open violation of D-10.** The three images inside the rich bodies are `<img>` tags
**hotlinked to jgive.com**, and D-10 now requires every body image to be a local Active Storage
attachment with no external hosts. The fix is to download those three files into
`db/seeds/images/`, attach them, and rewrite the tags in the seed file; nothing else in the app
has to change. Until that is done the campaign page depends on JGive continuing to serve them.

One more thing Phase 5 should know before styling the body. Action Text sanitises on render: `div`, `span`, `figure`, `img`, `blockquote`, `ul`
and the headings survive along with `class`, but `style`, `id`, `data-*`, `target` and `rel` are
stripped — so any layout that depends on the inline styles in the seeded markup has to come from
the stylesheet instead. The body also still carries JGive's own "About the Project" heading and
its trailing charity contact block, which overlaps the Non-Profit Info tab that D-00 puts out of
scope; trim it in the seed file if the Phase 5 page should not render it.

**Current suite:** 129 examples, 0 failures. Model specs for all seven models (validations,
enums, scopes, the conditional dedication rule, the installment rules, the 36-installment shape),
a factory for every model plus global donor traits in `spec/factories/shared_traits.rb`, a
`spec/factories_spec.rb` that creates every registered factory, and `spec/seeds_spec.rb` which
loads the seed file twice. The seeds spec asserts the campaign's *structure* — both locales, five
tiers in order with both labels, a rich body with headings and images, every seed image attached
to both locales, no duplicated blobs — rather than the wording, so the copy can be re-edited
without the suite churning. `yarn typecheck` and `yarn build` pass; the app boots.

**Factory vocabulary Phase 3 onward will want:** `:campaign` with `:with_contents` /
`:with_amount_tiers`; `:campaign_content` with `:english` / `:hebrew` / `:with_cover_images`;
`:donation` with `:paid`, `:failed`, `:in_gbp`, `:recurring` (builds the plan on the same
campaign) and `:with_dedication`; `:recurring_plan` with `:shortest` (2) / `:longest` (36);
`:dedication` with `:memory` and `:for_recurring_plan`; global traits `:name_only`,
`:amount_only`, `:with_comment`, `:different_receipt_name`.

**Deliberately not built (later phases own these):** the `Money` value object,
`ExchangeRateService` and any conversion or formatting (Phase 2); installment generation,
`ProcessDonationJob`, status transitions, the payment-outcome flag and the D-09 dedication
notification (Phase 3); controllers,
routes and serializers (Phase 4); everything front-end (Phases 5–7). `NoopJob` and its spec are
still here — Phase 1 added no real job to supersede them, so Phase 3 should delete them along
with `PagesController`, the `root` route and `Placeholder.vue` when it lands the first real
worker.

---

## Phase 2 — Money and currency (complete)

**What exists.** Four pieces, all of them plain Ruby: `Money` (`app/values/money.rb`),
`ExchangeRateService` and `FrankfurterClient` (`app/services/`), and `FetchExchangeRatesJob`.
Plus the snapshot callback on `Donation` and the money keys in `config/locales/en.yml` and the
new `config/locales/he.yml`.

**`Money` never becomes a Float, and that is enforced rather than merely intended.** The amount
is an `Integer` count of minor units; `Money.from_major` **raises** on a `Float` instead of
rounding one, taking `Integer` / `String` / `BigDecimal` / `Rational` instead; `*` refuses a
`Float` factor; conversion is `BigDecimal` end to end with a single explicit round to an integer
minor unit; and formatting is integer `divmod` plus string work, so it does not go near
`number_to_currency` (which would take the amount through `Float` on the way out). There is
deliberately **no `#to_f`** — `#to_d` returns an exact `BigDecimal` of the major amount. Rounding
is `ROUND_HALF_UP`, pinned by a spec pair that banker's rounding would fail. `SUBUNIT_FACTOR` is
a per-currency table rather than a bare `100`, so a currency with a different exponent would be a
data change.

**Formatting is per currency *and* per locale**, driven from the `money:` keys in the locale
files, not from code: `en` uses CLDR's symbol-first pattern (`₪180`, `$50`, `C$50`, `£50`) and
`he` uses CLDR's he-IL symbol-last pattern (`180 ₪`, `50 $`, `50 C$`, `50 £`). Minor units appear
only when non-zero, so a whole amount reads `₪180` and not `₪180.00`, matching the reference
site; thousands are grouped, so the goal renders `₪5,000,000`. `config.i18n.available_locales`
is now `%i[en he]`. **No directional marks are baked into formatted amounts** — Phase 7 owns
`dir="rtl"` and bidi isolation, which belong at the layout level; note also that Hebrew uses the
same Western digits for money, so what actually changes between locales is symbol placement.

**`ExchangeRateService`** reads `exchange_rates` once per instance (so one request prices every
amount at one consistent set of rates) and converts through ILS. `rate_to_ils` is **ILS per one
unit of the currency**; ILS returns exactly `1` without consulting the table at all, so an
ILS-only app works with an empty one. A currency with no row raises `MissingRateError` — never a
silent `1.0`, because quietly charging a donor at par is worse than failing. Watch out for one
Phase 1 trap the service works around: `pluck(:currency)` casts through the enum and returns
`"ils"` while the column holds `"ILS"`, so both ends are normalised. The specs also record what
the arithmetic does *not* promise: a round trip is not lossless (₪1 → GBP → ILS loses an agora),
so anything that must balance has to use the snapshotted ILS figure, not a re-conversion.

**`Donation` snapshots at creation** via a `before_validation on: :create` callback (before, so
the two columns are populated in time for their own numericality checks). It fills only what the
caller left blank, and `amount_ils_minor` is derived from **whichever rate ends up on the row**
rather than from a second lookup — so the two columns always agree and a historical row
re-derives from itself. Both assignments are lazy `||=`, so a row that arrives with both set
never touches the rate table; that is the seam **Phase 3 should use to give a recurring plan's
installments the rate the plan was priced at** instead of letting each month pick up that day's.
A currency with no rate on file fails the record (`errors.add(:currency, :no_exchange_rate)`,
message in both locale files) rather than pricing at par — note that errors added in a
`before_validation` survive, because `valid?` clears them *before* running those callbacks.
`Donation#money` and `#money_ils` return `Money` objects for Phase 4's serializer; `money_ils`
reads the column and never reconverts. **One Phase 1 spec changed**: `fx_rate_to_ils: nil` is now
*valid* on create, because it is a value the model supplies; the presence check still bites on
update and the zero/negative checks are unchanged.

**`FetchExchangeRatesJob` + `FrankfurterClient`.** One `GET {config.x.exchange_rate_api_url}
/v2/rates?base=ILS&quotes=USD,CAD,GBP` per refresh. The base URL is config
(`EXCHANGE_RATE_API_URL`, default `https://api.frankfurter.dev`). Frankfurter quotes the foreign
currency *per one ILS*, the inverse of what this app stores, so each rate is inverted in
`BigDecimal` and rounded to the 8 places the column holds. **ILS is skipped entirely** — never
requested, never written; the one rate that must not move cannot be moved. `fetched_at` is the
**fetch time, not the payload's `date`**, which is the ECB publication date and lags over
weekends and ECB holidays.

**Unlike the D-08 payment worker, this job retries** — the failure modes are opposite: a retried
charge is a second charge, but a retried rate fetch is free, and the rows already on file are
perfectly usable. `retry_on FrankfurterClient::FetchError, attempts: 5` with a block that logs
and **swallows** once the retries are exhausted, so an outage never crashes the app. Nothing is
written until every requested rate has parsed and validated, and the write is one transaction, so
a partial, malformed, zero or non-numeric payload leaves the table **byte-for-byte as it was** —
it cannot half-refresh the app's pricing or blank a rate. sidekiq-cron runs it hourly from
`config/schedule.yml`, registered in `Sidekiq.configure_server` only (the web process must not
install the schedule) and guarded so a worker that cannot reach Redis logs rather than dies.
Verified live: a real worker boots and registers the entry, and a real fetch moved USD/CAD/GBP
off their seeded fallbacks while leaving ILS at 1.0 with its original `fetched_at`. `db:seed`
after that does **not** push the refreshed rates back — the Phase 1 write-only-if-absent guard is
now load-bearing.

**No spec touches the network.** `webmock` is a test-group gem and
`spec/support/webmock.rb` calls `disable_net_connect!(allow_localhost: true)` for the whole
suite — localhost only because Capybara drives chromedriver over 127.0.0.1, which is a local
process, not egress. `spec/fixtures/exchange_rates/frankfurter_rates.json` is a **real, unedited
response** recorded 2026-07-26, with a README saying how to re-record it and which asserted
values derive from it; every provider spec stubs against that file. `spec/no_network_spec.rb`
guards the guard: it fails if anyone loosens the setting.

**Current suite:** 228 examples, 0 failures. New: `spec/values/money_spec.rb`,
`spec/services/exchange_rate_service_spec.rb`, `spec/services/frankfurter_client_spec.rb`,
`spec/jobs/fetch_exchange_rates_job_spec.rb`, `spec/models/donation_snapshot_spec.rb`,
`spec/no_network_spec.rb`. Coverage includes conversion across all four currencies in both
directions and cross-rate, rounding edges (including the half-up-versus-banker's pair), the
inversion maths asserted against the recorded payload, the missing-rate failure path, a spec
proving a later rate change does not restate a historical donation (and that a *new* one is
priced at the new rate, so only history is frozen), the job's success path, its failure paths
leaving rows intact, and formatting in both locales. `yarn typecheck` and `yarn build` pass; the
app boots.

**Two bits of test scaffolding later phases inherit.** `spec/support/time_helpers.rb` includes
`ActiveSupport::Testing::TimeHelpers` everywhere — Phase 3 will want it for D-03's
`scheduled_on <= Date.current`. `spec/support/rails_types.rb` derives `type: :model` for
`spec/services` and `spec/values`, which `infer_spec_type_from_file_location!` does not know
about; without it those specs run outside the transactional wrapper and leak rows. Add any new
plain-Ruby spec directory there. New factory trait: `:donation, :snapshotted` builds a donation
with both fx columns nil, the way the Phase 6 form will submit one; the default factory still
states the ILS identity values so the bulk of the suite needs no `exchange_rates` rows.

**Deliberately not built (later phases own these):** installment generation, `ProcessDonationJob`,
status transitions, the payment-outcome flag and the D-09 dedication notification (Phase 3);
controllers, routes and serializers, including the D-04 rule that a card shows the original
currency plus an ILS approximation and that favourite currency does not restate other people's
donations (Phase 4); all UI (Phases 5–7). `NoopJob`, `PagesController`, the `root` route and
`Placeholder.vue` are **still here** — Phase 2 added a real job but not a real page, so Phase 3
should still delete them when it lands `ProcessDonationJob`.

**Open items.** Phase 1's D-10 violation is untouched and still open: the three images inside the
seeded rich bodies are hotlinked to jgive.com and need downloading into `db/seeds/images/`.
Nothing in Phase 2 depends on it.

---

## Phase 3 — Payment simulation (complete)

**What exists.** The whole of D-08 and the trigger half of D-09: status transitions on `Donation`,
`ProcessDonationJob`, `PaymentOutcome`, recurring installment generation on `RecurringPlan`,
`SendDedicationEmailJob` and `DedicationMailer` with its templates in both locales. No controller,
no route, no UI — the seam Phase 6 will call is `RecurringPlan.create_with_installments!` for a
recurring donation and plain `Donation.create!` for a one-time one, both with
`requested_payment_outcome` set from the query param.

**The state machine is three states and two one-way moves.** A donation is created `pending`;
`#mark_paid!` and `#mark_failed!` are the only transitions, and both go through `#settle!`, which
refuses anything that is not currently `pending` and anything that is not a settled status —
`InvalidTransition`, not a silent no-op, because this is money. That guard is deliberately
redundant with `retry: false`: even a job delivered twice settles a donation once, and therefore
fires the D-09 notification once. New scopes `due(on = Date.current)` and `chargeable` (pending +
due) sit next to the Phase 1 `paid` / `publicly_visible`.

**`ProcessDonationJob` has `sidekiq_options retry: false`, and the specs prove it reaches Sidekiq
rather than merely being declared.** Sidekiq's Active Job adapter merges a job class's
`sidekiq_options` into the pushed payload (`Sidekiq::JobUtil#normalize_item`), so `"retry" =>
false` is really in the hash Redis receives — see below for the test setup that reads it. The job
takes a donation id and the raw `payment_outcome` param; it does nothing if the donation is gone,
already settled, or **not yet due** (D-03: an installment dated three months out is not a failed
charge, it is a charge whose month has not come).

**The `payment_outcome` gate is one function, not a convention.** `PaymentOutcome.resolve`
(`app/values/payment_outcome.rb`) is the only place that reads
`config.x.allow_payment_outcome_override`, so callers may pass the raw, untrusted param straight
through and "the param is ignored entirely when the flag is off" is a property of a single method.
Anything unrecognised — `refunded`, `true`, an array — settles to `paid`; only a literal `failed`
on a deployment that permits it fails. The flag defaults to **false** in
`config/application.rb` (`ALLOW_PAYMENT_OUTCOME_OVERRIDE`), and `development.rb` and `test.rb`
turn it on; Phase 8 sets the env var for the demo box. `config.x.deliver_dedication_emails`
(`DELIVER_DEDICATION_EMAILS`) is false everywhere and follows the same shape.

**Installment generation is explicit, not a callback.** `RecurringPlan.create_with_installments!`
wraps `create!` plus `#generate_installments!` in one transaction, so a commitment can never exist
without its months; `#generate_installments!` on its own is idempotent, so a retried submit cannot
double a donor's commitment. It is *not* an `after_create` hook on purpose: a plan is a useful
thing to build in isolation — the factories and half of Phase 1's specs do it — and a callback
that quietly writes 36 rows every time one is constructed makes that impossible, besides breaking
every existing spec that hand-builds an installment. Phase 6's controller must call the class
method. `scheduled_on` is `advance(months: n)` off the **plan's start date, not off the previous
installment**, so a plan started on the 31st lands on 28 February and returns to 31 March instead
of drifting a few days earlier every year.

**Installments inherit the donor block and the plan's price.** The copied attributes are listed
once, as `DonorDetails::COPIED_ATTRIBUTES`, next to the fields themselves, and a spec asserts an
installment matches its plan across the whole list — so a donor field added later cannot be
silently left uncopied. The dedication is **not** copied (D-02): `Donation#owning_dedication`
returns the donation's own dedication or, for an installment, reads through
`recurring_plan.dedication`. The FX rate is looked up **once per plan** and written onto all N
rows, which is exactly the `||=` seam Phase 2 left behind — `Donation#snapshot_exchange_rate` then
derives each `amount_ils_minor` from the supplied rate and never touches the rate table. Note the
plan itself has **no** fx column: with all N months created in the same instant the rows are the
snapshot, and adding `amount_ils_minor` to a plan would invite exactly the "₪6,480 today" reading
D-03 rules out.

**D-09 fires on the transition, not on creation.** `after_update_commit` guarded by
`saved_change_to_status == %w[pending paid]` — spelled out as a pair rather than asking `paid?`,
so a row created `paid` (a fixture, a backfill) and a paid row re-saved for any other reason do
not notify. `SendDedicationEmailJob` re-checks that the donation is paid, finds the dedication
through `#owning_dedication`, and then **stops**: with `deliver_dedication_emails` off it logs the
address it would have written to and returns without building a message. Unlike the payment worker
it keeps Sidekiq's default retries — sending a notification twice is an annoyance, not a second
charge.

**A 36-month plan enqueues 36 notifications, and that is a decision, not an accident.** One
commitment is one `Dedication` row, read once per paid month (D-02, D-09), so a donor who commits
for three years has the recipient told thirty-six times. `spec/jobs/send_dedication_email_job_spec.rb`
asserts the number explicitly alongside `Dedication.count == 1`. If that is ever the wrong answer,
D-09 is the place it changes.

**`DedicationMailer` is a real message, not a stub** — `notification.html.erb` and `.text.erb`,
copy in `en.yml` **and** `he.yml` under `dedication_mailer:`, honour/memory subject and lede,
`recipient_name` used for the greeting when the donor supplied one (memory only, D-06). Two things
Phase 7 and Phase 4 should know. First, **it deliberately never states the amount**: a dedication
notification does not need the sum, and leaving it out means D-07's privacy modes — which govern
what a *card on the page* renders — never have to be reinterpreted for a private message the donor
addressed themselves. Second, **it renders in `I18n.locale`, which for a job means the default
locale**: nothing in the schema records which language the donor filled the form in. Phase 7 should
decide whether that wants a column on the donation or a locale argument on the job, and should
review the Hebrew copy along with everything else it translates.

**Test setup later phases inherit.** `spec/support/sidekiq.rb` sets Sidekiq's global test mode to
`:fake` (via `Sidekiq.testing!(:fake)` — `require "sidekiq/testing"` is deprecated in Sidekiq 8)
and gives example groups a `:sidekiq` tag that swaps the Active Job adapter from `:test` to the
real `:sidekiq` one for the duration. That matters: the `:test` adapter never builds a Sidekiq
payload, so a spec running against it *cannot* tell whether `retry: false` reaches Redis or was
quietly ignored. Tagged specs get `enqueued_sidekiq_jobs`, `enqueued_sidekiq_jobs_for(JobClass)`,
`drain_sidekiq_jobs` and `clear_sidekiq_jobs`, which read the real pushed hash with the Active Job
wrapper unpacked. Fake mode is set globally and **without a block** on purpose — the block form
sets a thread-local mode that `Sidekiq::Testing.inline! { }` would then refuse to nest inside.
`spec/support/config_helpers.rb` adds `with_x_config(...) { }`, which flips `config.x` values for a
block and restores them, and is how the "override ignored when the flag is off" spec proves what
happens on a deployment configured unlike the test one.

**Current suite:** 302 examples, 0 failures. New: `spec/values/payment_outcome_spec.rb`,
`spec/models/donation_transitions_spec.rb`, `spec/models/recurring_plan_installments_spec.rb`,
`spec/jobs/process_donation_job_spec.rb`, `spec/jobs/send_dedication_email_job_spec.rb`,
`spec/mailers/dedication_mailer_spec.rb`. Between them they cover both transitions and every
refusal, the job enqueued on creation with the payload Sidekiq really pushes, the override honoured
and the override ignored, `publicly_visible` excluding pending and failed *after* a charge, a
36-month plan producing 36 pending rows and exactly one paid after processing today, time travel
proving installment #12 stays pending the day before its due date and becomes a card on it, and the
dedication job enqueued on `pending → paid` but not on creation, not on a paid-at-creation row, not
on a re-save and not on a failed charge. New factory trait: `:recurring_plan, :with_installments`;
the bare factory stays cheap on purpose. `yarn typecheck` and `yarn build` pass.

**Verified live, not just in specs.** Against the compose MySQL and Redis in development: a
36-month plan created 36 pending installments, a real `bundle exec sidekiq` worker drained all 37
enqueued jobs, exactly installment #1 went `paid`, a one-time GBP donation submitted with
`payment_outcome=failed` went `failed` (the flag is on in development), `publicly_visible` returned
1, and the dedication job logged `delivery disabled; not sending … to recipient@example.com`.
Nothing landed in the retry or dead sets. The test rows were destroyed afterwards, so the
development database is back to its seeded state.

**Scaffolding deleted:** `NoopJob` and `spec/jobs/noop_job_spec.rb` — `ProcessDonationJob`
supersedes them. **Still here, as instructed:** `PagesController`, the `root` route and
`Placeholder.vue`; Phase 4 owns replacing them.

**Deliberately not built (later phases own these):** any controller, route or serializer, including
the D-08 rule that only paid donations count toward progress and donor count on the page, and the
D-07 masking (Phase 4); the form that supplies `requested_payment_outcome` (Phase 6); all UI
(Phases 5–7); the demo box's `ALLOW_PAYMENT_OUTCOME_OVERRIDE=true` (Phase 8). There is also, by
design, **no scheduler**: D-03 says installment #2 simply waits, and nothing in scope wakes it up.
Phase 8's smoke checklist should charge a later installment by hand
(`ProcessDonationJob.perform_later(id)`) if it wants to show a second card.

**Open items.** Phase 1's D-10 violation is still open and untouched: the three images inside the
seeded rich bodies are hotlinked to jgive.com and need downloading into `db/seeds/images/`. Nothing
in Phase 3 depends on it.
