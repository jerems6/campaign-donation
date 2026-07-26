# Campaign Donation

A campaign donation page, built to the frozen decisions in
[docs/DECISIONS.md](docs/DECISIONS.md) and delivered in the phases listed in
[docs/PHASES.md](docs/PHASES.md). Progress notes live in [docs/PROGRESS.md](docs/PROGRESS.md).

**Live: <https://campaign-donation.duckdns.org>**

**Current state: Phases 0–6 and 8 complete.** The campaign page renders in English and Hebrew,
the two-step donation form writes, a Sidekiq worker settles the simulated charge, and the whole
thing is deployed to EC2 behind Let's Encrypt TLS. **Phase 7 — full RTL and Hebrew layout — is
outstanding**, so `/he/` URLs serve correct Hebrew *content* inside English chrome, left to
right.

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

Seed the demo campaign — idempotent, so it is safe to re-run:

```bash
bin/rails db:seed
```

That creates the Orange Garden campaign at
<http://localhost:3000/en/ils/campaigns/orange-garden>; `/` redirects there.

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
app/controllers/campaigns_controller.rb  the read side: one show action plus URL normalisation
app/controllers/donations_controller.rb  the write side: create, and nothing else
app/forms/donation_submission.rb         form object between D-06's field names and the models
app/serializers/                         the Inertia payload, one class per prop (D-13)
app/values/money.rb                      integer minor units; raises on a Float rather than rounding
app/values/payment_outcome.rb            the single place the demo's failure override is read
app/jobs/process_donation_job.rb         the simulated charge, retry: false
app/frontend/pages/Campaigns/Show.vue    the campaign page
app/frontend/components/                 nav, hero, progress bar, donation list, donation modal
db/seeds.rb                              the Orange Garden campaign — idempotent (D-10)
config/deploy.yml, Dockerfile            Kamal 2 deployment (D-12)
spec/                                    models, requests, jobs, mailers, system
```

## Deployment

**Live at <https://campaign-donation.duckdns.org>** — a single EC2 box (Ubuntu 26.04, amd64)
running five containers, deployed with **Kamal 2**. The full runbook is
**[docs/DEPLOY.md](docs/DEPLOY.md)**: instance sizing, security group, Docker install, DuckDNS,
the environment variables, first deploy, the smoke checklist and troubleshooting. This section is
the shape of it.

```
                  Let's Encrypt TLS
   internet ──443──▶ kamal-proxy ──▶ campaign-donation-web       (Puma)
                                     campaign-donation-sidekiq   (worker + sidekiq-cron)
                                              │
                                              ├─▶ campaign-donation-mysql   (8.4, volume)
                                              └─▶ campaign-donation-redis   (7, volume)
```

`rails new` ran with `--skip-kamal --skip-docker`, so the `Dockerfile`, `.dockerignore`,
`config/deploy.yml`, `.kamal/secrets` and `bin/docker-entrypoint` are all hand-written.

### Deploying

```bash
set -a; source .env; set +a   # see docs/DEPLOY.md §5 for the seven variables
kamal setup                   # first time: installs the proxy, accessories, both roles
kamal deploy                  # every time after
```

**Kamal builds from the current git commit, not the working tree** — commit before deploying, or
you will ship the previous revision without noticing.

### Four things worth knowing before you change any of it

**The build image needs Node as well as Ruby.** `vite_rails` hooks `vite:build` into
`assets:precompile`, so a Ruby-only build stage fails at the asset step. The final stage carries
neither Node nor a compiler, but it *does* carry `libmariadb3`, because `mysql2` links against it
and an image without it boots as far as the first query.

**The architecture is stated, not inferred** (`builder.arch: amd64`). Building on an arm64 Mac for
an amd64 host otherwise succeeds all the way through push and then dies on the host with
`exec format error`, which reads like a broken entrypoint rather than a wrong CPU.

**Sidekiq is a second role, and it is load-bearing.** `ProcessDonationJob` is what moves a donation
`pending → paid`, and only paid donations reach the progress bar, the donor count and the card
list. Deploy the web role alone and the app accepts a donation and then shows nothing.

**Three volumes, and each is the difference between a demo and a reset.** MySQL and Redis are Kamal
accessories, which keep their data inside the container unless given one. The third is `storage/`:
Active Storage runs on the local disk service, so the seeded cover images are bytes on that disk —
and `db:seed` will *not* restore them, because seeds skip an image that is already attached. The
records outlive the bytes and the page serves broken images. The volume is declared at the root of
`config/deploy.yml` so **both** roles get it: Active Storage enqueues `AnalyzeJob` on every attach,
and that job runs in the worker.

`db:prepare` and `db:seed` run from `bin/docker-entrypoint`, for the web command only, before Puma
binds its port.

### Secrets

The repo is public and **nothing secret is committed**. `.kamal/secrets` is committed and contains
no values — every line reads from the deploying shell. `config/master.key` is gitignored, excluded
from the Docker build context, and passed to the container as `RAILS_MASTER_KEY`.

---

## Key decisions

The full set, with reasoning, is in **[docs/DECISIONS.md](docs/DECISIONS.md)** (D-00 … D-13); the
payload contract in particular is D-13. These are the ones that shaped the most code.

**Money is integer minor units, and that is enforced rather than intended.** `Money.from_major`
**raises** on a `Float` instead of rounding one, `*` refuses a `Float` factor, conversion is
`BigDecimal` end to end, and there is deliberately no `#to_f`. Formatting is integer `divmod` and
string work, because `number_to_currency` would take the amount through `Float` on the way out.

**A recurring donation is a plan plus N rows, not one row with a multiplier.** A `RecurringPlan`
holds the commitment and every monthly charge is its own `Donation`, all created `pending` up front
with monthly `scheduled_on` dates. The worker only processes what is due, so a 36-month ₪180 plan
adds ₪180 to the progress bar today, not ₪6,480 — and it needs no scheduler to demonstrate.

**FX is snapshotted at creation, and a plan is priced once.** The rate and the ILS equivalent are
written onto the row, so a later rate move never restates history. A plan's rate is looked up once
and written onto all N installments, so month 30 credits the bar at the rate the donor committed
at.

**Privacy masking is absence, not concealment.** A `name_only` card carries no `amount` key and an
`amount_only` card no `donorName` key — not a null, not an empty string. There is no `privacy`
field in the payload at all: *which keys are present is the mode*, so the front end cannot drift
into rendering a value it was handed anyway. The specs assert the exact key set, and three of them
assert against the raw response body.

**Locale and currency are URL path segments**, matching the reference site, and **bad URLs redirect
rather than 404** — an unknown locale falls back to `en`, an unpriceable currency to `ILS`, all as
302s because they are corrections and defaults rather than permanent mappings.

**The four expensive props are lazy.** `campaign`, `progress`, `amountTiers` and `donations` are
lambdas, so "Show more" — a partial reload — builds only the feed and does not re-render the Action
Text body or re-run the progress aggregates. `donations` is also an Inertia merge prop keyed on
`id`, so appending and de-duplication are the transport's job rather than the page's.

**Seeds are idempotent, and blobs are keyed on filename *plus checksum*.** An unchanged image reuses
its blob so re-seeding is a no-op; an image replaced on disk purges the stale blob so the new bytes
actually reach the app. Matching on filename alone would have served the old image for ever.

**The payment worker has `retry: false`, and the state machine refuses a second settlement.** Both,
deliberately: a retried charge is a second charge, so `#settle!` raises on anything not currently
`pending` rather than silently no-opping. The rate refresher, by contrast, *does* retry — a retried
rate fetch is free — and writes nothing until the whole payload has parsed.

---

## Trade-offs

Things that were decided one way when the other way was defensible, and known limitations. Stated
here rather than left to be discovered.

**Offset pagination shifts by one if a donation is settled between two page requests.** The feed
tie-breaks on `id`, so rows cannot swap places *within* a query — but nothing stops the worker
settling a donation between the "Show more" click and its response, pushing the last card of page 1
to the top of page 2. The merge prop hides the duplicate half; a row that slid off the boundary the
other way simply appears on the next reload. A cursor would fix it, and the page needs `totalCount`
regardless. Right trade for a recent-donations feed; wrong one for an audit log.

**Donor count is `COUNT(DISTINCT donor_email)` — donors, not donations.** A recurring donor who has
paid twelve months is one donor. `donor_email` is the only identity the app has, because there are
no accounts. If the reference site counts donations instead, that is one line.

**Percent funded rounds down and is not capped.** A campaign one agora short reports 99%, never a
100% it has not reached; an overfunded one reports its real number and the front end clamps the
bar. Integer arithmetic, no Float.

**A 36-month plan with a dedication sends 36 notifications.** One commitment is one `Dedication`
record, read once per paid installment, because the trigger is the `pending → paid` transition. A
spec asserts the number explicitly, so if it is ever the wrong answer it fails loudly.

**There is no scheduler for later installments.** Installment #2 simply waits; nothing in scope
wakes it up. Demonstrating a second card means charging it by hand.

**Three images inside the campaign body are hotlinked to `jgive.com`.** Every asset the application
itself ships — cover images, fonts, icons — is local, and this is a single stated exception for
authored content, under JGive's reuse permission. The cost is stated rather than hidden: if JGive
stops serving those files, three figures inside the About-the-Project text render broken and the
rest of the page is unaffected.

**`ALLOW_PAYMENT_OUTCOME_OVERRIDE` is `true` on the deployed demo.** `?payment_outcome=failed`
forces the simulated charge to fail. Off by default everywhere else, and read in exactly one
function — but it is on in production here, deliberately, because otherwise the failure branch
cannot be shown at all. The blast radius is one simulated charge on an app that touches no real
money.

**Dedication email is built, addressed, enqueued — and never delivered.** There is no mail
provider, so `config.x.deliver_dedication_emails` is false and production additionally sets
`perform_deliveries = false`. Turning delivery on is two changes, not one.

**Vitest is not used.** Vue is covered by Capybara system specs against the real page instead of by
unit tests against mounted components. That buys confidence in the whole Rails → Inertia → Vue
round trip and costs speed and precise failure messages.

**One box, no redundancy, no CDN.** MySQL, Redis, the worker and the app share a host; there is no
replica, no backup schedule and no autoscaling — production hardening is explicitly out of scope.
Active Storage on local disk is part of that trade: it keeps every asset local, and it makes the
`storage` volume a single point of failure that S3 would not be.

**The deployed instance is undersized.** 1 GB of RAM and a 6.7 GB root volume: the stack only fits
because of a swap file, and the disk sits at ~98% because `mysql:8.4` alone is 1.12 GB and nothing
is reclaimable while all four images are in use. It runs, and the next deploy is the one that will
not. Growing the volume to 20 GB is the fix.
