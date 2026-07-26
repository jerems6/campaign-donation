# Campaign Donation

A campaign donation page, built to the frozen decisions in
[docs/DECISIONS.md](docs/DECISIONS.md) and delivered in the phases listed in
[docs/PHASES.md](docs/PHASES.md). Progress notes live in [docs/PROGRESS.md](docs/PROGRESS.md).

**Current state: Phase 0 (bootstrap).** The app boots and serves a single placeholder Vue page
through Inertia. There are no domain models, no real controllers and no styling yet.

## Stack

| Concern | What |
|---|---|
| Ruby | 4.0.6 (see `.ruby-version`) |
| Rails | 8.1 |
| Database | MySQL 8 |
| Front end | Vue 3 + TypeScript, bundled by Vite (`vite_rails`), managed with yarn |
| Page transport | Inertia.js (`inertia_rails`) |
| Jobs + cache | Sidekiq on Redis |
| Tests | RSpec, factory_bot, shoulda-matchers, Capybara + headless Chrome |

## Prerequisites

- **rbenv** with Ruby 4.0.6 installed (`rbenv install 4.0.6`)
- **Node.js 22** and **yarn 1.x**
- **Docker** with Compose — MySQL and Redis run as containers
- **Google Chrome** — system specs drive it headlessly. No chromedriver install needed;
  `selenium-webdriver` fetches a matching driver via Selenium Manager.

## Setup

From the repository root:

```bash
# 1. Ruby and JS dependencies
bundle install
yarn install

# 2. Start MySQL 8 and Redis
docker compose up -d

# 3. Create the development and test databases
bin/rails db:prepare
```

### Ports

`compose.yaml` publishes on **non-default host ports** so it cannot collide with a MySQL or
Redis already installed on your machine:

| Service | Host port | Configured by |
|---|---|---|
| MySQL | 3307 | `DB_PORT` (see `config/database.yml`) |
| Redis | 6380 | `REDIS_URL` |
| Rails | 3000 | `PORT` |
| Vite dev server | 3036 | `config/vite.json` |

To point the app at your own MySQL/Redis instead of the containers, set `DB_HOST`, `DB_PORT`,
`DB_USERNAME`, `DB_PASSWORD` and `REDIS_URL` in the environment.

### Exchange rates

`EXCHANGE_RATE_API_URL` sets the provider (`config.x.exchange_rate_api_url`), defaulting to
`https://api.frankfurter.dev`. `FetchExchangeRatesJob` refreshes the `exchange_rates` table
from it hourly via sidekiq-cron (`config/schedule.yml`), and the cron entry is registered by
the **Sidekiq server process only** — `bin/dev` starts one. The app needs no network to run:
`db/seeds.rb` writes fallback rates, and a failed refresh leaves the existing rows alone.

To refresh by hand:

```bash
bin/rails runner 'FetchExchangeRatesJob.perform_now'
```

## Running the app

```bash
bin/dev
```

This runs three processes via `foreman` (see `Procfile.dev`): Puma on
<http://localhost:3000>, the Vite dev server, and a Sidekiq worker. The root URL renders the
placeholder Vue page.

To run Sidekiq on its own:

```bash
bundle exec sidekiq -C config/sidekiq.yml
```

You can prove the queue round trip with the Phase 0 smoke job — enqueue it and watch the worker
log it:

```bash
bin/rails runner 'NoopJob.perform_later("hello")'
```

## Tests

```bash
bundle exec rspec
```

MySQL and Redis must be running (`docker compose up -d`). System specs need Chrome; Vite builds
the test bundle automatically on the first asset request, so no separate build step is required.

**The suite makes no outbound network calls.** WebMock is enabled globally in
`spec/support/webmock.rb` (localhost stays open only for chromedriver), and the exchange-rate
provider is stubbed against a recorded response in `spec/fixtures/exchange_rates/`. CI has no
egress, and `spec/no_network_spec.rb` fails if that guard is ever loosened.

Front-end checks:

```bash
yarn typecheck   # vue-tsc over the Vue/TS sources
yarn build       # production Vite build into public/vite
```

## Continuous integration

`.github/workflows/ci.yml` runs on every push to `main` and every pull request: it boots MySQL
and Redis service containers, type checks, builds the production and test asset bundles, and
runs `bundle exec rspec` (request, job and Capybara system specs). Capybara screenshots are
uploaded as an artifact when a run fails.

## Layout

```
app/controllers/pages_controller.rb   placeholder Inertia action (Phase 0 only)
app/frontend/entrypoints/inertia.ts   Inertia + Vue bootstrap
app/frontend/pages/                   Inertia page components
app/jobs/noop_job.rb                  Sidekiq smoke job (Phase 0 only)
compose.yaml                          MySQL 8 + Redis for local development
spec/requests, spec/system, spec/jobs RSpec suites
```

## Deployment

Not yet — Phase 8 owns Kamal deployment (D-12).
