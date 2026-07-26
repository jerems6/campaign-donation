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
