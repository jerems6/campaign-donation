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

**What Phase 1 can rely on.** A booting app with a working DB connection and an empty
`db/schema.rb`; run `bin/rails db:prepare` after adding migrations. Action Text and Active
Storage gems are present in the Rails default stack but their **migrations have not been
installed** — Phase 1 owns `bin/rails action_text:install` and `active_storage:install`, per its
own scope line. There are no models, no factories and no seeds yet.

**Deliberately not built (later phases own these):** any domain model or migration (Phase 1),
currency handling (Phase 2), `ProcessDonationJob` and the payment-outcome config flag (Phase 3),
the real `/:locale/:currency/campaigns/:slug` route and serializers (Phase 4), all styling and
design tokens (Phase 5), Kamal and the Dockerfile (Phase 8).

**Scaffolding to delete when superseded:** `PagesController`, the `root` route,
`app/frontend/pages/Placeholder.vue`, `NoopJob` and its spec. `InertiaController` is worth
keeping — it is the installer's convention for `inertia_share`, and Phase 4 will want it.

**Open items.**
- **D-03 is still unconfirmed** and Phase 1 depends on it. The proposed reading — a
  `RecurringPlan` holding the commitment, all N installments created `pending` up front, only
  those with `scheduled_on <= Date.current` processed — needs a yes before Phase 1 writes the
  schema.
- `DECISIONS.md` and `PHASES.md` live at the repository root, but `PHASES.md` refers to
  `docs/PROGRESS.md`. This file follows that instruction; move all three together if you would
  rather they sit in one place.
