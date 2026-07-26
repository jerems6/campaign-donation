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
