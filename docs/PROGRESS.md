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

---

## Phase 4 — Read-side backend (complete)

**What exists.** One route, one controller, six serializers and a deliberately ugly Vue page.
`GET /:locale/:currency/campaigns/:slug` renders the `Campaigns/Show` Inertia component with the
whole page as props; everything else in this phase exists to make that URL right or to make its
payload right. The Phase 0 scaffolding is gone: `PagesController`, the `root` route and
`Placeholder.vue` are deleted along with their two specs, and `root` now redirects rather than
rendering.

**The URL is the D-05 shape and nothing gets to 404 by accident.** The canonical route lives
inside `scope ":locale/:currency"` with constraints on both segments. Three fallback routes catch
everything that names a campaign without a usable pair — no segments, locale only, or a pair that
does not match the constraints — and `CampaignsController#resolve` redirects to the canonical URL
with whatever it could salvage: an unsupported locale becomes `en`, an unsupported currency
becomes `ILS`, and an upper-case segment is simply downcased. `/` redirects to the seeded
campaign at the default locale and currency, so Phase 8's bare hostname resolves to a real page;
it 404s only against a database with no campaign in it at all, which is an unseeded deploy rather
than a case to invent a page for.

**Every one of these redirects is a 302, and that is a decision.** They are corrections and
defaults, not permanent canonical mappings: the default campaign, the default locale and the set
of priceable currencies can all change, and a 301 cached in a visitor's browser would outlive the
change. One more redirect works the same way — a currency with **no exchange rate on file** falls
back to ILS rather than 500ing or quietly pricing at par, because the amount tiers cannot be
stated honestly without a rate. ILS itself never consults the rate table (Phase 2's identity
shortcut), so the fallback always terminates.

**The route constraints are literals and there is a spec whose job is to notice.** Routes are
drawn before app constants are guaranteed to be loaded, so `config/routes.rb` spells `en|he` and
`ils|usd|cad|gbp` out. `spec/requests/campaign_show_spec.rb` then walks `CampaignContent::LOCALES`
and `CurrencyEnum::CURRENCIES` themselves and asserts all eight combinations still route and echo
their segments back — so adding a locale or a currency to a model without touching the route
fails in the suite, not in production.

**`LocalisedUrl` is where the two segments are normalised, once.** It exposes `current_locale`
("en") and `current_currency` (`"ILS"` — the ISO code, because that is what `Money`,
`ExchangeRate` and the enum all speak, while the URL carries `ils`), and defines
`default_url_options` so every path helper and redirect in the controller carries both segments
without restating them. `I18n.locale` is set with an `around_action`, not a `before_action`:
it is thread-local and a `before` would leak the request's locale into whatever the thread
serves next.

**The payload contract is now written down as D-13**, not left in code comments — camelCase keys,
`{ amountMinor, currency, formatted }` for every amount, masking-by-absence, donors-not-donations,
percent rounded down and uncapped, tiers in both currencies, redirect-don't-404. Read D-13 before
changing a prop; it is the thing Phase 5 and Phase 6 build against.

**Masking is absence, and the specs are built to fail if that ever softens.** `DonationSerializer`
omits the key: a `name_only` card has no `amount` key and an `amount_only` card no `donorName`
key, not a null and not an empty string (D-07). `amountIls` is masked alongside `amount`, because
it is the same fact in another currency and hiding one while shipping the other would hide
nothing. There is deliberately **no `privacy` field** in the payload — which keys are present *is*
the mode, so the front end cannot drift into rendering a value it was handed anyway.

**A correction to the Phase 0 note, which matters for anyone writing these assertions.** Phase 0
recorded that `inertia_rails`' `have_no_prop` matcher "is exactly what Phase 4 needs" for this.
It is not. `have_no_prop` is built by `define_key_absent_matcher`, which calls
`props.key?(...)` — **top-level props only**. It cannot see inside `props[:donations][:items][0]`,
which is where every masked field actually lives. `spec/requests/campaign_privacy_spec.rb`
therefore reads the parsed prop hash directly and asserts the card's **exact key set** with `eq`,
which fails both when a masked key reappears and when an unexpected one is added, plus explicit
`not_to have_key` lines so the failure message names the regression. Note also that
`expect(...).not_to include(a, b)` is *not* usable here: it is satisfied when only one of the two
is missing. Belt and braces on top of that, three examples assert against `response.body` — the
initial page's props are embedded in the HTML, so that is the whole payload the browser is handed,
and a leaked name or sum shows up there whatever the template does. One of those examples has a
subtlety worth keeping: it needs a *second* paid donation, because masking hides a card's figure
and cannot hide that donation from the progress total. Asserting that a masked donation's amount
is absent from a document whose aggregate *is* that amount asserts the wrong thing.

**Progress reads paid donations only and reads them the way D-03 means.** `raised` sums
`amount_ils_minor` — the snapshot, so a rate that moves later does not restate the bar — and a
36-month ₪180 plan contributes ₪180 today, not ₪6,480, which is specced against a real 36-row
plan with one installment paid. `donorCount` is `COUNT(DISTINCT donor_email)`: **donors, not
donations**, so a recurring donor who has paid twelve months is one donor. That is an
interpretation of D-03's "donor count", now recorded in D-13; if the reference site counts
donations instead, D-13 is the place it changes and `ProgressSerializer#donor_count` is the only
line that moves. `percent` is integer division, so it rounds down — a campaign one agora short
reports 99% and never a 100% it has not reached — and it is uncapped, because an overfunded
campaign should say so and clamping a bar's width is the front end's business.

**Donation cards obey D-04 regardless of the viewer.** A card reports the currency the donor gave
in, plus an ILS approximation when that was not ILS, and the ILS line is omitted when the donation
was already in ILS because there is nothing to approximate. The viewer's favourite currency
reaches exactly two places in the whole payload: the amount-tier figures (the form's defaults) and
the top-level `currency` echo. It never touches a card. Verified live as well as in specs — a GBP
donation viewed at `/he/usd/` renders `50 £` with `204.29 ₪` under it.

**Campaign content is rendered server-side.** `CampaignSerializer` picks the `CampaignContent`
for the requested locale, falls back to the default locale's when that language has not been
written, and reports which one it actually used as `contentLocale` so the front end knows the
fallback happened; only a campaign with content in *no* locale is a 404. The rich body crosses as
Action Text's own rendered, sanitised HTML — `body.to_s`, not the raw markup and not the RichText
record's default `as_json` — which keeps Trix out of the client bundle entirely (there is no
authoring UI, D-10). Cover images are same-origin **paths**, not URLs, so no host has to be
configured correctly per environment.

**Pagination is hand-rolled: two integers and a `LIMIT`.** No gem — the page needs a total count
for "Show more" anyway. `DonationFeedSerializer` paginates `publicly_visible` (paid, newest first,
tie-broken by id, so a page boundary cannot duplicate or skip), ten to a page from
`CampaignsController::DONATIONS_PER_PAGE`, and reports `page` / `perPage` / `totalCount` /
`totalPages` / `nextPage`. `nextPage` is `nil` rather than an out-of-range number, so "Show more"
is a question the front end asks of the payload rather than one it works out. A page past the end
is an empty feed, not an error; a missing, zero, negative or non-numeric `page` is page 1.
**Phase 5 should consider re-declaring `donations` as an Inertia merge prop** so "Show more"
appends instead of replacing — the payload shape already supports it and nothing here would change.

**Current suite: 364 examples, 0 failures** — 302 inherited, minus the two placeholder specs,
plus 61 request examples and 3 system ones. `spec/requests/` now holds `campaign_show_spec.rb`
(the exact prop payload via `have_exact_props`, both locales, all four currencies, the content
fallback, cover images), `campaign_privacy_spec.rb` (the three modes and the absence assertions
above), `campaign_progress_spec.rb`, `campaign_donations_feed_spec.rb` (pagination, boundaries,
paid-only, one card per paid installment) and `campaign_routing_spec.rb` (every redirect, plus
root against an empty database). `spec/system/campaign_page_spec.rb` replaces the placeholder
system spec and proves the Rails → Inertia → Vue round trip still works, including that a masked
name is absent from the rendered DOM. No spec touches the network; `spec/no_network_spec.rb` is
untouched and still green. `yarn typecheck` and `yarn build` pass — the nested
`pages/Campaigns/Show.vue` resolves fine through `@inertiajs/vite`.

**One factory trap that cost a debugging round, worth knowing.** `:donation` states
`amount_ils_minor { 18_000 }` and `fx_rate_to_ils { 1.0 }` outright, and `Donation`'s snapshot
callback is `||=`, so `create(:donation, amount_minor: 25_000)` silently keeps an ILS equivalent
of ₪180 and every progress assertion built on it is wrong in a way that still passes. Use the
`:snapshotted` trait whenever you override `amount_minor` — it nils both columns and lets the
model derive them, which needs no `exchange_rates` row for ILS.

**Also added:** `spec/serializers` to the derived-metadata list in `spec/support/rails_types.rb`.
Phase 4 writes no serializer specs — the request specs cover them against the real payload, which
is stronger — but that directory is an obvious place for a later phase to add one, and without a
Rails type it would run outside the transactional wrapper and leak rows.

**Verified live, not just in specs.** Against the compose MySQL and Redis in development, with the
real seeded Orange Garden campaign: `/` and `/fr/eur/campaigns/orange-garden` both 302 to
`/en/ils/campaigns/orange-garden`; `/he/gbp/…` returned the Hebrew title, subtitle, body and tier
labels with `44.05 £` tier amounts against `180 ₪` authored, and both seeded cover images as
`/rails/active_storage/…` paths; three donations in the three privacy modes produced exactly the
right key sets on their cards, and a public GBP donation viewed at `/he/usd/` reported `50 £` plus
`204.29 ₪`. The four test donations were destroyed afterwards, so the development database is back
to its seeded state.

**Deliberately not built (later phases own these):** all styling, design tokens, the layout, the
nav bar and its combined `EN | ILS` dropdown, the hero carousel, the tab strip, relative
timestamps and comment truncation (Phase 5) — `Campaigns/Show.vue` renders the props with
`data-testid` hooks and nothing else, and Phase 5 should replace its template wholesale; the
donation form and anything that writes (Phase 6); `dir="rtl"`, the full `he` locale files and
Hebrew date formatting (Phase 7) — note the payload is already locale-correct, so Phase 7's job
here is presentation, not serialization; Kamal and the Dockerfile (Phase 8). The payload also
carries no list of available locales or currencies: the nav control that needs them is Phase 5's,
and it can add two lines to `CampaignPageSerializer`.

**Open items.** Phase 1's D-10 violation is still open and now more visible: the three `<img>`
tags inside the seeded rich bodies are hotlinked to jgive.com, and the campaign page **renders
those bodies**, so the live page currently depends on JGive continuing to serve three files. The
ready-to-use seed-cleanup prompt is in `docs/HANDOVER.md` §7. Nothing in Phase 4 depends on it,
and the specs use factory bodies, so the suite is unaffected either way. Also still outstanding
from the handover: nothing has been pushed and CI has never run — the workflow does build test
assets before `rspec`, so the new system spec should be fine, but that is unverified.

---

## Phase 4 — review corrections (complete)

Four changes on top of the Phase 4 commit, from review. Suite is **373 examples, 0 failures**;
`yarn typecheck` and `yarn build` pass.

**D-04 now records what Phase 3 built.** A recurring plan is priced once: the rate is looked up at
plan creation and written onto every installment, so month 30 credits the progress bar at the rate
the donor committed at. It was implemented, and in `PROGRESS.md`, but missing from the decision
doc. The entry also records why the plan itself has no FX column — with all N months created in the
same instant the rows *are* the snapshot, and an `amount_ils_minor` on the plan would invite the
"₪6,480 today" reading D-03 rules out.

**Props are lazy now, which is what makes "Show more" cheap.** `campaign`, `progress`,
`amountTiers` and `donations` are lambdas; `locale` and `currency` stay plain strings.
`InertiaRails::PropsResolver` calls a prop only if the request asks for it, so a partial reload of
`donations` no longer re-renders the Action Text body, re-runs the progress aggregates or re-prices
every tier through the rate table just to return one more page of cards. The resolved payload is
byte-identical: `have_exact_props` passes unchanged, which was the point of asserting it that way.

**One trap here, and it is not obvious.** `InertiaRails::PropEvaluator` resolves a Proc with
`controller.instance_exec(&prop)`, so inside a prop lambda `self` is the **controller**, not the
serializer — a bare `-> { amount_tiers }` raises `NameError` on `CampaignsController`. Captured
locals survive `instance_exec`; the receiver does not. `CampaignPageSerializer#to_h` therefore
captures `serializer = self` and each lambda goes through it, which is also why the four
`*_props` methods are public. Anything Phase 5 or 6 adds to this payload has to do the same.

**A second consequence, now recorded in D-13: no prop may depend on another having been
evaluated.** With eager props that was accidentally safe; with lazy ones a partial reload can
resolve `donations` and nothing else.

**Partial reloads needed a test helper, because the gem's does not work for this.**
`inertia_reload_only` sends no `X-Inertia-Version`, and `InertiaRails::Middleware` answers a
versioned GET whose version does not match with a **409** and an `X-Inertia-Location` — correct
behaviour, but it means the shipped helper cannot exercise a *successful* partial reload. It also
repeats `request.fullpath`, so it cannot ask for page 2. `spec/support/inertia_helpers.rb` adds
`inertia_partial_get(path, only:, component:, params:)`, which sends the configured version and
takes a path. Phase 5 will want it for the real "Show more".

**Both flagged code comments turned out to be true, and both are now specced rather than trusted.**
`Donation.publicly_visible` already had the `id: :desc` tie-break, and `DonorDetails` already
normalises `donor_email` with `strip.downcase` on write. The comments were rewritten to name where
the behaviour actually lives and to stop overclaiming: the feed's comment now says what the
tie-break does and does *not* buy — a donation reaching `paid` between two page requests still
shifts the window by one, which is inherent to offset pagination and the right trade for a recent-
donations feed. New examples pin both: donations created with a **deliberately identical
`created_at`** page without repeating or skipping (that is the case the tie-break exists for, and
the earlier boundary spec only passed because distinct microsecond timestamps hid it), and three
donations submitted as `Dana@Example.com`, `  dana@example.com  ` and `DANA@EXAMPLE.COM` count as
one donor. That last one matters because Phase 6 submits the field as free text.

**Preloading cut the page from 17 queries to 11, and found two things on the way.**

- **`Campaign#content_for` was throwing the preload away.** It used `find_by`, which issues a
  query even against an already-loaded association, so every preloaded content row, rich text,
  attachment and blob was re-fetched one query at a time — including a separate `SELECT` per
  cover-image blob. It now uses `detect`, which reads the loaded records and, when nothing is
  loaded, costs one query for at most two rows. This is the load-bearing piece of the whole
  preload; if it ever goes back to `find_by`, the N+1 returns silently.
- **`ProgressSerializer` was running the same `SUM` twice**, because `to_h` and `percent` each
  called `raised`. Memoised.

**And one correction to the review instruction itself: `embeds_attachments: :blob` is deliberately
*not* in the preload.** It looks like the fix for a body full of images — it is what
`with_all_rich_text` preloads — but it does not help, and it is worth knowing why before someone
adds it back. Rendering an embed never goes through the `embeds` association: Action Text resolves
each `<action-text-attachment sgid="…">` through `ActionText::Attachable.from_attachable_sgid`,
which is a `GlobalID::Locator.locate_signed`, i.e. a fresh `find` per node. Rails has no identity
map, so the preloaded blob is not the object the locator hands back. Measured by counting SQL:
including it added two queries (the embed attachments, and their blobs in one `IN`) and removed
none of the three per-embed lookups. The preload keeps `campaign_contents`, `rich_text_body` and
the `cover_images` attachment/blob chain, all of which measurably work.

**Three query-count specs guard this**, using a new `queries_issued` helper in
`spec/support/query_counting.rb`. They assert relative counts, not absolute ones, so they do not
churn when an unrelated query is added: four cover images cost no more queries than one, and a body
with three embedded images costs exactly two more than one. That last is a **characterisation
test** — it pins a known limitation rather than a guarantee, and it is written to fail if anyone
changes the situation in either direction. If a later phase caches the rendered body (the obvious
fix, and the reason D-01 puts Redis behind `config.cache_store`), that spec should start failing,
and that is the signal to update it, not to delete it.

**Verified live** against compose MySQL/Redis with the real seeded campaign, in both locales: `en`
and `he` each render their own title, subtitle, body and tier labels, cover images serve from
`/rails/active_storage/…`, and money formats symbol-first in `en` and symbol-last in `he`. A full
load returns all seven prop keys; a partial reload with `X-Inertia-Partial-Data: donations`
returns **200 with exactly `errors` and `donations`**. The check created no rows — the development
database is still at its seeded state.

**D-10 is still open, and this session did not close it.** The instruction to clear the
open-violation note assumed the seed cleanup ("part A") had landed; it has not — its text was not
in the prompt, and `db/seeds.rb` still carries five `<img>` tags hotlinked to `jgive.com` across
the two locales. The live check above confirms it directly: the cover images are local, but every
image *inside* the rich bodies still resolves to an external host, so the deployed page depends on
JGive continuing to serve them. The ready-to-use prompt is in `docs/HANDOVER.md` §7. Nothing in
this session depends on it — the specs use factory bodies — but the body-embed query spec above was
written with it in mind, because those bodies carry three images each.

---

## Phase 5 — Front end: layout and campaign page (complete)

**What exists.** A real campaign page. `app/frontend/` now holds a stylesheet trio (`styles/`),
three small TypeScript modules (`lib/`), one layout, seven components and the rewritten
`pages/Campaigns/Show.vue`. The backend moved by two lines and one prop declaration; everything
else in this phase is client-side. Phase 4's deliberately ugly template is gone.

**Two decisions were amended before any of it was written, and both were overdue.**

**D-10's open violation is closed as a decision, not fixed as a defect.** The three images
embedded in the seeded rich bodies — five `<img>` tags across the two locales — stay hotlinked to
`jgive.com`. D-10 now states the exception and its reasoning: JGive granted permission to
reproduce the application and reuse its assets, the signed blob URLs carry `"exp":null` so they do
not expire, and the bodies are **authored content**, the one thing in this app a human wrote rather
than the app generating. Rewriting somebody's article to satisfy a rule about the application's own
assets is the wrong trade. The exception is written narrowly — those three images, inside
`campaign_contents.body`, and nothing else; cover images, fonts and every future asset stay local —
and the cost is stated rather than hidden. `db/seeds.rb` is untouched. **Note for whoever maintains
`docs/HANDOVER.md`:** its §7 "Seed cleanup" prompt is now obsolete and contradicts the amended
D-10. That file is untracked, so this session left it alone.

**D-13 now records the offset-pagination shift** that Phase 4's review found and left in a code
comment. A donation reaching `paid` between two page requests pushes every later row down one, so
the last card of page 1 arrives at the top of page 2. `totalCount` is on every page of the feed, not
just the first, so a client that kept the previous value can see the count move. Phase 6 should
treat it as known, not rediscover it.

**And D-11 gained a D-11a**, because the two pieces D-11 named but never measured were needed
before they could be built. They were read out of the reference site's own stylesheet and JS bundle
rather than eyeballed.

- **The palette is MUI theme variables**, and D-11's two greens are `success.main` (`#008043`) and
  `success.light` (`#14AE5C`). The full grey ramp is now recorded. One thing D-11 flattened: in the
  progress block **the label is black and only the figure is green** — "12% funded" is `#191919`
  with `12%` in `#14AE5C`.
- **The progress bar is an SVG line, not a div**: round-capped, `#008043` fill on a `#B1B1B1`
  track, 20px stroke, 60px tall (40px on mobile), with `inset = height/2 + 10` and
  `travel = width - height - 20`. The wrapper bleeds `margin: 0 -30px` so the caps sit outside the
  text block. The fill draws itself in over 4.5s and the accent-coloured heart fades in at 2s.
- **The hero is react-slick with dots only**: one slide, 6s autoplay, 1s transition, infinite, no
  arrows, `27.083vw` tall (`65.625vw` on mobile), 11px magenta dots.

**The body is treated as hostile markup, and the styling is built around that.** `campaign.body`
is Action Text's sanitised output of authored HTML this app does not control. It **already opens
with its own "About the Project" heading**, so the page renders none — a section heading here would
put two on the screen — and it still carries JGive's CSS-module class names
(`MenuItemAbout-module__header___wpi2I`, `RichTextContent-module__…`) plus MUI's `mui-*` utilities,
because the sanitizer keeps `class` while stripping `style`, `id`, `data-*`, `target` and `rel`.
Two rules follow and both are enforced by construction. Every class and custom property this app
defines is `cd-`-prefixed, so a collision would have to be deliberate. And **`styles/base.css`
contains no element selector at all** beyond `html`, `body` and box-sizing: a global `h2 { margin: 0 }`
would silently restyle somebody's article. The body's own typography lives in `RichBody.vue`, where
every rule is nested under `.cd-rich-body` and reaches the injected nodes through `:deep()`.

One thing the seeded body still carries that nothing in scope owns: a trailing charity contact
block ending in a "Go to non-profit's page" link to `/new/en/ils/charity-organizations/2602`, which
is a JGive route and 404s here. It is authored content, D-00 puts Non-Profit Info out of scope, and
this session was told not to touch the seeds — so it renders as authored. If it should go, it goes
in `db/seeds.rb`, not in a template.

**"Show more" is a partial reload of `donations` and the appending is the transport's, not the
page's.** `donations` is now declared `InertiaRails.merge(append: { items: :id })`, which puts
`donations.items` in `mergeProps` and `donations.items.id` in `matchPropsOn`. Inertia's client
therefore concatenates the incoming cards onto the ones already rendered, replaces `page`,
`totalCount` and `nextPage` with the fresh values, and — because of the id match — replaces a row it
has already seen **in place** rather than rendering it twice. That is the duplicate half of D-13's
shift, handled without a line of deduplication in any component. `router.reload` is used rather than
`router.get`: it preserves scroll, state and URL by construction, and its options type does not even
accept those flags. A MergeProp is still resolved on demand, so nothing about Phase 4's laziness
changed — a partial reload of `donations` builds the feed and nothing else, and the existing
"does not build the props it was not asked for" spec still passes untouched.

**Two props were added to `CampaignPageSerializer` and nothing else on the server moved.**
`availableLocales` and `availableCurrencies` are `LocalisedUrl::LOCALES` and
`LocalisedUrl::CURRENCIES` — plain frozen arrays, deliberately not lambdas. D-13's "anything that
costs a query or a render belongs in a lambda" is about expense, and these cost neither; wrapping a
frozen constant would allocate a Proc and an `instance_exec` to hand back an array already in memory
while implying a cost that is not there. They come from `LocalisedUrl` rather than the model enums
because that concern is the definition of what a URL segment may be, and the nav's whole job is to
build URLs the router will not redirect away from. They carry **codes only**: the language endonyms
and the currency symbols the chips print are presentation, and the one place a currency symbol is
load-bearing on the server is the `formatted` string, which already crosses.

**`have_exact_props` in `campaign_show_spec.rb` was changed deliberately, not loosened.** The two
new keys are stated as literals — `%w[en he]`, `%w[ILS USD CAD GBP]` — rather than derived from
`LocalisedUrl`, so adding a locale or a currency has to be a deliberate edit to the contract rather
than a silent one. That is the same reasoning as the route-constraint spec, from the opposite
direction: that one walks the model constants to prove the router keeps up, this one pins the
payload so it cannot drift without someone noticing.

**Everything the nav does is a navigation.** The `EN | ILS` dropdown holds the language toggle and
the four currency chips in one popover closed by `Done`, matching the reference. Each option is an
Inertia `<Link>` to a different `/:locale/:currency/` URL (D-05) — there is no "apply" step and no
client state to apply, which is why `Done` only closes the menu. It also closes on Escape and on a
click outside.

**The donation card branches on key presence and there is no `privacy` field to branch on** (D-07,
D-13). `v-if="donation.amount"` and `v-if="donation.donorName"` are the whole of it, which is what
makes masking-by-absence a property the template cannot undo. Timestamps are relative through
`Intl.RelativeTimeFormat` — no date library, and it already knows both of D-05's locales, so `he`
reads "לפני שעתיים" for free. Comments truncate at 120 characters behind Show more / Show less, and
both the comment and the timestamp render in all three privacy modes.

**The five tabs all render; four of them are `<button disabled>`.** Leaderboard, Teams, Non-Profit
Info and Updates are out of scope (D-00), and the strip would not look like the reference with one
tab in it. They are greyed, unfocusable, announced as disabled and titled with why. `<a href>` to
a route that does not exist would look identical until somebody clicked it.

**The amount tiers and the DONATE button render but nothing is wired** — Phase 6 owns the form, the
modal and the presets' behaviour. They are here because D-11 gives them tokens, because the page's
shape needs them, and because the tiers are where D-04's conversion becomes visible: each shows the
figure in the viewer's currency with the authored ILS figure beneath when the two differ. They are
live `<button>`s rather than disabled ones because Phase 6 turns them into the form's radio group in
place.

**Simona is committed to the repo.** Five `.woff` files in `app/frontend/fonts/`, declared with
local `@font-face` rules and fingerprinted by Vite — an application asset, so D-10's local-hosting
rule applies and it is not hotlinked. There is no 700 face; `font-weight: 700` resolves to the 800
Bold by CSS font matching, which is why D-11's tokens read 700 and the files say Bold. This is done
under the same reuse permission as the campaign imagery, and D-11a says how to back it out if that
permission is ever read more narrowly: delete the five files and drop to the fallback stack, one
file changed.

**One layout bug found by looking rather than by testing, and worth knowing about.** The progress
bar's `width: calc(100% + 60px); margin: 0 -30px` bleed makes the document 60px wider than the
viewport, and on a phone that pushed *everything* — the nav's own control included — off the right
edge. The reference contains it with `overflow-x: hidden` on its page root; this uses
**`overflow-x: clip`**, which looks the same but does not turn the element into a scroll container
and therefore does not silently break the `position: sticky` on the donations column inside it.
Verified afterwards with device emulation: `scrollWidth == clientWidth == 390`.

**Current suite: 398 examples, 0 failures** — 374 inherited, plus 1 request example and 23 system
ones. `spec/system/` now holds `campaign_page_spec.rb` (rewritten around the real markup: title,
subtitle, progress figures, the SVG bar with its accent-coloured marker read from the *computed*
fill, the body rendered as HTML with exactly one "About the Project", the inert tabs, the carousel's
dot-per-image and clone slide, Hebrew content at the `he` URL, and — carried forward unchanged in
intent — **a masked donor's name absent from the rendered document**), `donation_list_spec.rb` (the
three privacy modes, the ILS approximation and its masking, comment truncation both ways, a comment
on a masked card, and Show more proving the first page is still on screen after the second arrives)
and `localization_menu_spec.rb` (both controls in one popover, locale and currency each changing the
URL, each preserving the other, Done, click-outside, and a walk over the model constants asserting
the control offers exactly the segments the router accepts). One new request example pins the merge
metadata — `mergeProps` and `matchPropsOn` are transport keys, not props, so it reads
`response.parsed_body` rather than `inertia.props`, which cannot see them.

**The three query-count specs are untouched and still green, including the body-embed
characterisation test.** That one is written to fail if a later phase caches the rendered body —
Phase 5 did not, so it did not, and nothing about it needed updating. If a future phase does cache
it, that failure is the signal to update the example, not to delete it.

**Verified live, not just in specs.** Against the compose MySQL and Redis with the real seeded
Orange Garden campaign and twelve paid donations across the three privacy modes (one in GBP):
`/en/ils/` renders the hero, the ₪ figures, the tier buttons, the authored body with its own
heading and its JGive class names intact, and the donation list; `/he/gbp/` renders the Hebrew
title, subtitle and body with money symbol-last (`2,844.29 ₪`) and tiers priced in GBP
(`44.05 £`) against the ILS original — chrome still in English, and no RTL, both of which are Phase
7's. A partial reload with `X-Inertia-Partial-Data: donations` and `?page=2` returned **200 with
exactly `errors` and `donations`**, the merge metadata, page 2 of 12, and card key sets that
confirm the masking (`name_only` with no `amount`, `amount_only` with no `donorName`). Desktop and
mobile were screenshotted at 1440 and 390 CSS pixels. The twelve test donations were destroyed
afterwards, so the development database is back to its seeded state: 1 campaign, 2 contents, 5
tiers, 4 rates, 0 donations.

**Deliberately not built (later phases own these):** the donation form, the routed two-step modal,
the presets' wiring and anything that writes (Phase 6) — the tier buttons and DONATE are surface
only; `dir="rtl"`, mirrored layout, Hebrew date formatting and the `he` half of
`app/frontend/lib/strings.ts` (Phase 7) — that file is deliberately `Partial` for `he` and falls
back to `en` key by key, so a `/he/` page today renders correct Hebrew *content* inside English
chrome rather than inside blanks; Kamal and the Dockerfile (Phase 8). The reference's header
hamburger, cart, search and login are not reproduced — D-00 puts them out of scope and dead
ornaments would be worse than their absence.

**Open items.** Nothing blocking. Still outstanding from the handover and untouched by this
session: nothing has been pushed and CI has never run — five phases now, and the workflow has
grown a font directory, five `.woff` binaries and 23 system specs since anyone last thought about
it.

---

## Phase 6 — Donation form (complete)

**What exists.** The app writes. `POST /:locale/:currency/campaigns/:slug/donations`
creates a `pending` donation — or a `RecurringPlan` and all N of its installments —
plus a `Dedication`, and hands the charge to `ProcessDonationJob`. In front of it,
a two-step routed modal: `app/frontend/components/DonationModal.vue` and its two
step components, opened from Phase 5's DONATE button and from the tier buttons it
left inert. Five new server files (`AmountInput`, `DonationSubmission`,
`DonationsController`, and edits to the router and the page serializer), three new
client components and one new client module.

**The modal is routed, and the routes render the campaign page.** `/donate/amount`
and `/donate/details` are `campaigns#show` with a `:step` segment, echoed back as a
`donationStep` prop; the overlay sits on that page rather than being a page of its
own, so nothing behind it is rebuilt when the step changes. Stepping is
`router.get(..., { only: ['donationStep'] })` — a partial reload of one string.
What that buys is not tidiness: the back button steps back, a reload reopens the
modal where it was, and a failed submit has a URL for the server to redirect to.

**Validation errors round-trip because nothing round-trips.** Every navigation and
the submit pass `preserveState`, so the modal is never remounted and `useForm`
keeps the whole form — step 1 included — across a failed step 2. There is no
second copy on the server to lose. What the server owes is a **303** back to the
step-2 URL and an errors hash keyed by the names the form renders, which is why
`DonationSubmission` translates in both directions: `donor_email` in,
`donor.email` out, with the label taken from `donations.fields.*` so a message
reads "Dedicatee's name can't be blank" and not "Dedication dedicatee name".

**`reset: ['donations']` is the trap on the submit, and it is now written down.**
D-13 says a new paid donation shifts the feed by one, so the pages a donor had
appended are stale the moment a submit succeeds — which reads like a job for
Inertia's reset. It is not. The client treats **any** visit carrying `only`,
`except` or `reset` as a partial reload and sends the reset keys as the `only`
list, so the redirect came back with `donations` alone: no `flash`, no
`donationStep`, and a modal that never closed. It is also unnecessary —
`mergeProps` is applied only to a partial reload, so a full visit replaces the
feed outright, which *is* the reset. Found by reading the response in the log
after a system spec failed on a missing flash, then confirmed in
`@inertiajs/core`'s own source. The submit is now a plain visit and the reasoning
is a comment beside it and D-14.

**The amount is the piece that got the most attention, and it is one file.**
`AmountInput.parse` is a regular expression and integer arithmetic — no `to_f`, no
`BigDecimal`, no rounding, because rounding is the behaviour that must not happen
here. It accepts `180`, `180.5`, `180.50` and `" 180 "`, and refuses `180.005`,
`1,800`, `180.`, `.5`, `-180`, `0`, `1e3`, `""`, a Float and anything over a
hundred million major units, each with a reason the form can print. Nineteen
examples in `spec/values/amount_input_spec.rb` state, for every rejection, what
`to_f` would have returned instead — `"1,800".to_f` is `1.0`, `"1e3".to_f` is
`1000.0`, `"180.005".to_f * 100` is `18000.499999999996`. The client mirrors the
same rules in `app/frontend/lib/amount.ts` to disable Continue; the server's parse
is the one that decides, and a request spec drives all eight ugly inputs through
the real endpoint.

**Two real defects were found by the specs rather than by review.**

- **`has_one` does not validate its target.** Only `has_many` does. A donation
  built with an invalid dedication saved happily and dropped the dedication on the
  floor — the donor asks for a notification, the charge goes through, and nothing
  was ever written to notify from (D-09). Both owners now declare
  `has_one :dedication, ..., validate: true`, and `DonationSubmission` unpacks the
  resulting `dedication: is invalid` into the child's own per-field errors,
  because "is invalid" is useless to a form with five dedication fields on it.
- **A nested transaction is not a transaction.** The submission wraps its writes
  so a `Donation`'s `after_create_commit` cannot hand a row to the worker before
  the dedication exists. Without `requires_new: true` that block joins whatever
  transaction encloses it, so a raise unwinds to the caller without undoing
  anything — invisible in production, where nothing wraps a request, and very
  visible under `use_transactional_fixtures`, where the "nothing was written"
  example failed. The savepoint makes the rollback structural rather than
  incidental.

**The honest message about a failed charge is that there is no message.**
`config.x.allow_payment_outcome_override` was checked before anything was built on
it: it is **not** set in `config/environments/production.rb` and defaults to false
in `config/application.rb`, so the param is ignored there and nothing user-facing
may depend on it. The form never sends one. Settlement is asynchronous and there
is no gateway (D-00), so the notice after a submit says the donation is being
processed and *will appear once the payment is confirmed* — it does not promise
success, and a `failed` outcome is an absence: the card never appears. Saying more
at submit time would need a gateway this app does not have. The note is also on
the form itself, before the donor commits, not only afterwards.

**`flash` is a new shared prop and `donationStep` a new plain one**, and both are
in the `have_exact_props` contract now rather than slipped in. Neither is a
lambda, for `availableLocales`' reason: flash is two strings already read off the
session and the step is a route segment, so D-13's "anything that costs a query or
a render belongs in a lambda" does not apply. Both are filtered out of a partial
reload with everything else, which is why the Phase 4 example asserting "Show more
returns exactly `errors` and `donations`" still passes untouched.

**One narrow, stated exception to D-13's server-side formatting.** The recurring
total — `× 12` → `Equals: ₪2,160` — updates as the donor types and the server has
never seen the number, so `lib/amount.ts` mirrors `Money#format` for that one
string: symbol first in `en`, symbol last with a space in `he`, no minor units
when there are none. Verified live against the real thing — a GBP tier at
`/he/gbp/` printed `Equals: 1,585.80 £`, which is £44.05 × 36 formatted the way
the server formats every other amount on that page.

**Hebrew validation messages, found by looking rather than by testing.** A failed
submit on a `/he/` URL printed I18n's *"Translation missing. Options considered
were: …"* paragraph into the phone field: Rails ships its own validation messages
in `en` only and `rails-i18n` is not in the Gemfile. `config/locales/he.yml` now
carries the nine messages this form can actually produce, marked for Phase 7 to
review as Phase 2 marked the mailer copy, and `config.i18n.fallbacks` moved from
`production.rb` to `application.rb` so the *next* missing key reads as English
rather than as an error report. Phase 7's completeness spec is what should catch a
gap — the fallback hides it from the donor, not from the suite.

**The form is `novalidate`, deliberately.** The email and phone inputs keep their
types so a phone offers the right keyboard, but the browser's own validation is
off. It was found the way these things are: a system spec's submit produced no
request at all, because Chrome had silently swallowed it over an invalid
`type="email"`. Two validators disagreeing about the same field is worse than one,
and the server is the only authority on whether a donation is valid.

**Two other decisions worth knowing.** The **currency is the URL's, never the
form's** — the route segments are dropped before the params are permitted, so
`DonationSubmission` is handed no currency at all and takes the one the controller
resolved; the `currency` field D-06 lists is carried for fidelity with jgive's
shape and is not an instruction. And **`wrap_parameters format: []`** on the
donations controller, because ParamsWrapper was adding a partial copy of the body
under a `donation` key nothing reads and logging an unpermitted-parameter warning
on every submit.

**Current suite: 480 examples, 0 failures** — 398 inherited, plus 19 for
`AmountInput`, 49 request examples for create, and 14 system examples for the
form. `spec/support/active_job.rb` is new: rspec-rails wires
`ActiveJob::TestHelper` into `type: :job` only, and from here on draining the
queue *is* the second half of the behaviour under test. Two Phase 4 examples were
edited rather than loosened — the `have_exact_props` payload and the full-load key
list both name `flash` and `donationStep` as literals, so adding a prop stays a
deliberate edit to the contract.

**Verified live** against the compose MySQL and Redis with a **real Sidekiq
worker**, twice. A `name_only` ILS donation of `212.50` with a memory dedication:
the deliberate email failure came back to step 2 with "Email is invalid" and step 1
still held `212.50`, `Sarah Levi` and `Yosef Levi`; the corrected submit landed on
the campaign page with the notice and an empty feed; three seconds later the worker
had settled it and the card showed the name, the comment and **no amount**, with
`₪212.50` in the progress block — the masking is about the card, not about the
total. `Live.Check@Example.COM` was stored as `live.check@example.com`, the model's
normalisation and not the controller's. The worker log shows `SendDedicationEmailJob`
running and logging *"delivery disabled; not sending"* — enqueued, not delivered
(D-09). Then a 36-month GBP plan submitted from `/he/gbp/`: 36 rows, **one** FX rate
across all of them, exactly one `paid` and 35 `pending`, dated 2026-07-26 through
2029-06-26. All of it was destroyed afterwards — the development database is back to
its seeded state: 1 campaign, 2 contents, 5 tiers, 4 rates, 0 donations.

**Deliberately not built (later phases own these):** no payment gateway, card
fields or tokenisation — a donation is created `pending` and the placeholder worker
resolves it (D-00, D-08); no accounts, login or admin; no scheduler for later
installments — D-03 has none on purpose, and the demo charges month two by hand
with `ProcessDonationJob.perform_later(id)`; `dir="rtl"`, mirrored layout and the
full Hebrew set (Phase 7) — Hebrew text renders, RTL does not, and the form's
chrome is still English through `strings.ts`'s deliberate `en` fallback; Kamal and
the Dockerfile (Phase 8).

**Open items.** Nothing blocking. Still outstanding and untouched: nothing has been
pushed and CI has never run — six phases now. Phase 7 should review the Hebrew
strings added here (`donations.*` and `errors.messages.*` in `he.yml`) alongside
everything else it translates, and its completeness spec will be the first thing
that can prove the set is whole.


---

## Phase 8 — Deploy (build complete; live deploy not yet run)

**Read this first, because two things about this session are not the usual shape.**

**The kickoff prompt's premise was out of date.** It said Phases 5, 6 and 7 were not built and that
the app was "the Phase 4 read side: a real campaign route serving an unstyled props-only Vue page".
Phase 5 is in fact complete and merged (`e2f4bfa`, merge `950178b`), and `PHASES.md` line 14 already
reads `[x] 5`. What gets deployed is therefore the styled campaign page — hero carousel, progress
SVG, nav dropdown, tab strip and donation list — not a props dump. Nothing in this session's scope
changed as a result: Phase 8 builds no front end either way.

**A second Claude Code session was building Phase 6 in the same working directory at the same
time.** Its work was present and uncommitted while this session ran: `app/controllers/
donations_controller.rb`, `app/forms/donation_submission.rb`, `app/values/amount_input.rb`,
`app/frontend/lib/amount.ts`, and edits to `campaigns_controller.rb`, `inertia_controller.rb`,
`campaign_page_serializer.rb`, `routes.rb`, `strings.ts` and both locale files. **None of it is in
this commit** — everything was staged by explicit path. Two consequences worth recording. The
suite is red in the shared checkout (`campaign_show_spec.rb`, 2 failures, on `donationStep` and
`flash` props that Phase 6 adds and this session never touched); on `main` the same file is green,
and none of Phase 8's files are loaded by the test environment at all. And this session created the
`phase-8-deploy` branch in that shared checkout, which moved HEAD off `main` underneath the other
session — see **Open items**.

**What exists.** Five new files and one edited config, none of which the application loads at
runtime in development or test.

- **`Dockerfile`** — three stages over `ruby:4.0.6-slim-trixie`. A shared `base` carries the
  runtime packages so the build and final stages cannot drift; `build` adds the compiler, the MySQL
  headers and **Node**, because `vite_rails` hooks `vite:build` into `assets:precompile` (D-01) and
  a Ruby-only build image fails there; the final stage copies the bundle and the built app and
  nothing else. Node comes from the nodejs.org tarball rather than apt, pinned next to the version
  CI uses, and switches on BuildKit's `TARGETARCH` so a native arm64 build still works for local
  testing even though the deploy is pinned to amd64. The final image runs as uid 1000 and carries
  `libmariadb3` — mysql2 links against it, and a final stage without it boots as far as the first
  query and then dies with `cannot open shared object file`.
- **`.dockerignore`** — excludes `config/master.key`, `node_modules`, `public/vite*`, `tmp/`,
  `spec/`, `storage/*`, `log/*` and `.kamal/`. Two of those are load-bearing rather than
  housekeeping and the file says so: the master key must not be baked into a layer of an image
  published to a public Docker Hub repo, and `node_modules` / `public/vite` are *outputs* — leaving
  a developer's arm64 `node_modules` in the context copies it into an amd64 image.
- **`config/deploy.yml`** — web role, Sidekiq role, MySQL 8.4 and Redis 7 accessories, one storage
  volume, `builder.arch: amd64`, proxy with `ssl: true` and a `/up` healthcheck. Host, DuckDNS
  domain and Docker Hub username are read from the environment, so a fork deploys elsewhere without
  editing the file.
- **`.kamal/secrets`** — committed, and contains no values. Every line reads from the deploying
  shell (`RAILS_MASTER_KEY`, `MYSQL_ROOT_PASSWORD`, `KAMAL_REGISTRY_PASSWORD`), and `DB_PASSWORD`
  is derived from `MYSQL_ROOT_PASSWORD` because the app and the MySQL image name the same password
  differently. `config/master.key` was confirmed untracked (`git ls-files` returns nothing) and
  `.gitignore`'s `/config/*.key` covers it.
- **`bin/docker-entrypoint`** — runs `db:prepare` and `db:seed` (D-12) for the web command only.
- **`config/environments/production.rb`** — reviewed against what this app needs rather than
  rewritten. Redis cache store and the Sidekiq queue adapter were already correct and live in
  `config/application.rb`; `force_ssl`, `assume_ssl` and the local Active Storage service were
  already right and are now commented with *why*. Changed: mailer delivery is switched off outright
  (`perform_deliveries = false`, `raise_delivery_errors = false`) as a second line of defence
  behind D-09's feature flag, and `default_url_options[:host]` reads `APP_HOST` instead of the
  generated `example.com`.

**Everything above was verified by running the real amd64 image locally, not by reading it.** The
image was built with `docker buildx --platform linux/amd64`, confirmed `linux/amd64`, and run as
both roles against throwaway `mysql:8.4` and `redis:7-alpine` containers on a shared volume — the
same four-container shape `deploy.yml` describes. Results: the image contains no `config/
master.key`, no `node_modules`, no `spec/`, no compiler and no Node; it runs as uid 1000; the
entrypoint ran `db:prepare` and `db:seed` and Puma bound port 3000; `/up` returned 200; `/`
redirected to `/en/ils/campaigns/orange-garden`; both locales rendered their own content
(`הגן הכתום` with `180 ₪` symbol-last at the `he` URL); the Vite bundle and both cover images
served real bytes (295,651 and 244,882) from the mounted volume. A donation created through
`bin/rails runner` was picked up by the **live worker container** and moved `pending → paid` in
266ms, after which the page reported `raised ₪250`, `donorCount 1` and one card. The web container
was then destroyed and recreated against the same volumes — the donation survived, the cover images
still served 200, and the counts were unchanged at `campaigns=1 contents=2 tiers=5 rates=4 blobs=2
attachments=4`, matching Phase 1's verified seed state. `sidekiq-cron` registered
`fetch_exchange_rates 17 * * * *`. Everything was torn down afterwards.

**One real bug was found by doing that rather than by reasoning about it, and it is the kind that
would have been miserable to debug on the host.** The first `deploy.yml` gave the storage volume to
the web role only. The worker's log then showed `ActiveStorage::AnalyzeJob` downloading blob keys —
Active Storage enqueues that job itself on every attach, so `db:seed` schedules four of them, and
they run in the *Sidekiq* container. With no volume there, every one fails on the first deploy
against an empty disk, in the retry set, looking like a database problem. Kamal 2 only accepts
`volumes` at the root, which applies it to all roles, so the fix and the correct answer are the
same line. `kamal config` also rejected the per-role form outright, which is how the constraint
surfaced.

**`docs/DEPLOY.md` is the runbook** — instance type and AMI (and why `t3.micro` OOMs), security
group rules (and why 3306 and 6379 stay shut: both accessories publish to `127.0.0.1` only), the
Docker install, DuckDNS setup including the EC2-restarts-change-your-IP trap, the seven environment
variables, `kamal setup`, the smoke checklist, how to redeploy after Phases 5–7 land, and a
troubleshooting table. It states one expected non-failure: the three body images served by
`jgive.com` are D-10's stated exception, not a broken deploy.

**D-12 gained a D-12a** recording what this session settled: why Sidekiq is a role and not an
option, why all three volumes exist and why the storage one belongs to both roles, why the schema
work is in the entrypoint rather than a Kamal hook, why the build architecture is stated, and — the
one D-08 explicitly left open — that **`ALLOW_PAYMENT_OUTCOME_OVERRIDE` is `true` on this deploy**.
That is a deliberate choice: with the flag off the `payment_outcome` param is ignored entirely and
the failed branch of the payment simulation cannot be demonstrated at all, and the blast radius is
one simulated charge on an app that processes no real money and holds no accounts (D-00).
`DELIVER_DEDICATION_EMAILS` stays false.

**No serializer, route or spec was changed.** The only application file this session touched is
`config/environments/production.rb`, which the test environment never loads.

**Deliberately not built (later phases own these):** nothing was added to the front end, the
donation form or the write side, and no RTL or Hebrew layout work was done — the `he` page deploys
LTR with English chrome, which is Phase 7's to fix and is stated as expected in the smoke
checklist.

**Open items.**

- **This branch was created in a shared working directory while another session was mid-phase.**
  `git checkout -b phase-8-deploy` moved HEAD off `main` underneath the Phase 6 session, and this
  session also briefly checked `main` out and back (with the tree stashed and restored — nothing
  was lost, and `git status` was identical afterwards). If the Phase 6 session commits without
  noticing, its work lands on `phase-8-deploy`. Whoever reconciles these two branches should check
  that first.
- **Still outstanding from the handover, and now five phases old: nothing has been pushed and CI
  has never run.** Phase 8 adds a `Dockerfile` the workflow does not build and does not otherwise
  touch `.github/workflows/ci.yml`.

---

## Phase 8 — Deploy: live (complete)

**It is up: <https://campaign-donation.duckdns.org>.** Deployed with `kamal setup` from commit
`00804cf`, on an Ubuntu 26.04 amd64 EC2 box at `18.206.220.119`, image
`jerems6/campaign-donation`. Five containers: `kamal-proxy`, `campaign-donation-web`,
`campaign-donation-sidekiq`, `campaign-donation-mysql`, `campaign-donation-redis`.

**Everything in `docs/DEPLOY.md` §7 was run against the live host and passed.**

- `https://…/` → **302** to `/en/ils/campaigns/orange-garden`; `http://` → **301** to `https://`.
- `/en/ils/…` **200**, "The Orange Garden", tier `₪180`, both cover images **200** with the right
  byte counts (295,651 and 244,882) off the Kamal storage volume.
- `/he/gbp/…` **200**, `הגן הכתום`, `contentLocale=he`, tier `38.22 £` against the authored
  `180 ₪`, money symbol-last. Chrome is English and the layout is LTR — Phase 7's, and expected.
- **TLS issued by Let's Encrypt** (`issuer=/C=US/O=Let's Encrypt/CN=YE1`,
  `CN=campaign-donation.duckdns.org`, valid to 24 Oct 2026). `/up` **200**.
- **A donation was created on the host and settled by the live Sidekiq worker** — `pending → paid`,
  the page moved to `₪500 / 1 donor` with two cards, and the donations were destroyed afterwards.
  Sidekiq finished at `RETRY=0 DEAD=0 PROCESSED=7 FAILED=0`, with
  `CRON=["fetch_exchange_rates"]` registered.
- **A second `kamal deploy` wiped nothing.** A marker donation and the seed counts were identical
  before and after (`campaigns=1 contents=2 tiers=5 rates=4 blobs=2 attachments=4`), and the cover
  images still served the same bytes. The database is now back to `donations=0`.

**Three things this session got wrong and had to correct, all of them now in the runbook.**

- **`kamal app exec` runs on every role unless given `-r`.** The "create one donation" step created
  two — one from the web container, one from Sidekiq — and the page showed two cards for a
  checklist that asked for one. All four `app exec` lines in §7 now carry `-r web`.
- **`registry.username` was written as a secret lookup** (`- KAMAL_REGISTRY_USERNAME`). Kamal
  resolves the list form through `.kamal/secrets`, so the first `kamal setup` died with
  `Secret 'KAMAL_REGISTRY_USERNAME' not found`. It is a plain ERB value now — a Docker Hub username
  is half the public image name, not a secret. Fixed in `00804cf`.
- **The image size in §2 was wrong, twice.** `docker image ls` on the build machine reported
  221 MB; on the host the same image occupies **868 MB**. The compressed manifest is not the
  on-disk size, and the runbook now states the measured figures for all four images.

**The instance is undersized, and this is the one thing left that needs an owner.** It is 1 GB RAM
and a 6.7 GB root volume. Both were known before deploying and the maintainer chose to try it
as-is, which was reasonable — but the outcome should be recorded rather than left to be
rediscovered:

- **Disk reached 99% (99 MB free) after the second deploy.** `docker system prune -af` reclaimed
  **0 bytes**, because all four images are in use — 2.2 GB of images is the floor, not slack.
  `apt-get clean` and a journal vacuum brought it to 303 MB free, which is a reprieve and not a
  fix. **Growing the EBS volume to 20 GB is the fix**, and it is online and non-destructive:
  modify the volume, then `sudo growpart /dev/nvme0n1 1 && sudo resize2fs /dev/root`.
- **Memory is only viable because of swap.** A 1 GB swap file was added to the host before
  deploying; the stack settles at ~585 MB resident plus **617 MB of swap in use**. Without it this
  box would OOM. The swap file also costs 1 GB of the very root volume that is short.

**Host preparation done by this session, beyond what the repo holds:** Docker 29.6.2 installed via
`get.docker.com`, `ubuntu` added to the `docker` group, the 1 GB swap file created and added to
`/etc/fstab`, and `mysql:8.4` / `redis:7-alpine` pre-pulled.

**Two operational notes.** The security group is currently wider than it needs to be — it was
opened up while diagnosing a lockout — and should be narrowed back to 22, 80 and 443. That is not
currently exposing the database (both accessories publish to `127.0.0.1` only, verified) but it is
a poor default to leave on a public-repo demo. And the web log carries a steady trickle of
`ActionController::RoutingError` for `/.env`, `/console`, `/server-status` and similar: internet
background scanning against a public IP, not a fault.

**A Docker Hub personal access token had to be replaced.** The one in the build machine's
credential store was expired and was being sent on every pull, which made even
`docker pull alpine` fail with `incorrect username or password` — a misleading error, because the
credentials were being *offered*, not required. `docker logout` restored anonymous pulls. That old
token's value was read from the credential store while diagnosing and should be treated as
disclosed; it has been replaced.

**Branch state, and it needs untangling by hand.** Phase 6 was being built by a second session in
the same checkout throughout, and it briefly committed onto `phase-8-deploy` (`0b372ef`) before
re-doing the work cleanly on `phase-6-donation-form` (`2bccac9`). The two commits differ only by
this phase's files, so nothing is lost either way. To stay out of that session's way, the live
deploy was run from a **separate git worktree** on a branch named **`phase-8-deploy-live`**, which
is `54bac59` plus the registry fix `00804cf` and this entry. **That branch is what is deployed and
what should be merged**; `phase-8-deploy` in the main checkout is the tangled one.
