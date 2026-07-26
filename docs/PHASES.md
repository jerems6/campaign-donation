# PHASES.md

Nine sessions. **One phase per Claude Code session.** Sessions share no context — each one
starts by reading `DECISIONS.md` and this file, and ends by ticking its box below and
committing.

Rules that apply to every phase:

- Do not build anything a later phase owns. If you find yourself needing it, stub it and note it.
- Every phase ends green: `bundle exec rspec` passes, `yarn build` passes, and the app boots.
- Every phase ends with a commit on its own branch and a one-paragraph note appended to
  `docs/PROGRESS.md` saying what exists now and what the next phase can rely on.

Progress: `[x] 0` `[x] 1` `[x] 2` `[x] 3` `[ ] 4` `[ ] 5` `[ ] 6` `[ ] 7` `[ ] 8`

---

## Phase 0 — Bootstrap

Ruby 4.0.6 via rbenv; `rails new` with MySQL; Vite + Vue 3 + TS + Inertia wired end to end;
RSpec + factory_bot + shoulda-matchers + Capybara; Sidekiq + Redis; `compose.yaml` running
MySQL and Redis locally; GitHub Actions running rspec; README with setup steps.
Also installed here rather than in Phase 1: the Action Text and Active Storage migrations.

**Done when:** `bin/dev` serves a Vue page rendered through Inertia, `rspec` is green,
`sidekiq` boots and drains a no-op job.
**Tests:** one request spec asserting the Inertia response component + props; one Capybara
system spec that loads the page and sees Vue-rendered text.
**Do not:** create any domain model, controller, or styling.

---

## Phase 1 — Domain model

All tables and models from `DECISIONS.md` D-02: `Campaign`, `CampaignContent`, `AmountTier`,
`ExchangeRate`, `RecurringPlan`, `Donation`, `Dedication`. Enums, validations, associations,
scopes (`paid`, `publicly_visible`). Idempotent `db/seeds.rb` reproducing the Orange Garden
campaign in EN and HE with its five tiers.

**Depends on:** D-03 — confirmed 2026-07-26. Action Text and Active Storage were installed in
Phase 0, so `has_rich_text` and `has_many_attached` are ready to use.
**Done when:** `rails db:seed` twice in a row leaves exactly one campaign, fully populated.
**Tests:** model specs (validations, enums, scopes, conditional dedication rules — e.g.
`recipient_name` only meaningful for `memory`), factories for every model, a seeds spec.
**Do not:** touch controllers, currency conversion, or the front end.

---

## Phase 2 — Money and currency

`Money`-style value object over minor units. `ExchangeRateService` (lookup + convert).
`FetchExchangeRatesJob` with sidekiq-cron and a pluggable provider, falling back to seeded
rates. Snapshotting of `fx_rate_to_ils` + `amount_ils_minor` on donation creation. Formatting
per currency **and** per locale (`₪180` / `$50` / `C$50` / `£50`, Hebrew numerals in `he`).

**Done when:** a donation created in GBP stores its rate and ILS equivalent, and formatting is
correct in both locales.
**Tests:** service specs for all four currencies, rounding edges, missing-rate failure, and a
spec proving a later rate change does not alter a historical donation.
**Do not:** build UI.

---

## Phase 3 — Payment simulation

`pending → paid | failed` transitions. `ProcessDonationJob` with `retry: false`, enqueued on
creation. The `payment_outcome` override gated behind the config flag (D-08). Recurring
installment generation per D-03, with the worker processing only what is due. Also here, because
the trigger is the transition: D-09's `DedicationMailer` and `SendDedicationEmailJob`, enqueued
when a donation reaches `paid` and its owner has a dedication — once per paid installment for a
recurring plan, read through the plan (D-02).

**Done when:** creating a donation enqueues the job; running it flips status; a 36-month plan
produces 36 pending rows and exactly one paid after processing today.
**Tests:** job specs with `Sidekiq::Testing`, transition specs, a spec proving the override is
ignored when the flag is off, and a spec proving non-paid donations are excluded from
`publicly_visible`. For D-09: the dedication job is enqueued on `pending → paid`, **not** on
creation and **not** on a failed charge, and a plan whose installments are paid over time
enqueues one per paid installment.
**Do not:** build UI.

---

## Phase 4 — Read-side backend

`CampaignsController#show` at `/:locale/:currency/campaigns/:slug`, with locale/currency
constraints and redirects for bad segments. Inertia prop serializers for campaign content,
progress (raised / percent / donor count / goal), amount tiers, and paginated donations for
"Show more". **Server-side privacy masking** (D-07).

**Done when:** props are correct for both locales × all four currencies.
**Tests:** request specs asserting the exact prop payload per locale, per currency, and per
privacy mode — including an explicit assertion that a `name_only` donation's amount and an
`amount_only` donation's name are **absent from the payload**, not merely hidden.
**Do not:** style anything.

---

## Phase 5 — Front end: layout and campaign page

Design tokens from D-11 as CSS custom properties. App layout + nav bar with the combined
`EN | ILS` dropdown (language toggle, four currency chips, Done button). Campaign page: hero
carousel, progress block, title/subtitle, DONATE button, two-tab strip, Project Info rich text,
Recent donations list with relative timestamps and Show more / Show less comment truncation.

**Done when:** the page is visually close to the reference at desktop and mobile widths.
**Tests:** system specs covering each privacy mode's card rendering, comment truncation,
"Show more" pagination, and the nav dropdown changing locale and currency.
**Do not:** build the donation form.

---

## Phase 6 — Donation form

Two-step routed modal per D-06. Step 1: one-time/recurring, tier buttons with labels, Other,
period selector with live `× amount` → `Equals` total, comment, dedication block with the
conditional Recipient's Name, privacy select. Step 2: donor details plus the different-receipt-
name block. Client and server validation. Submit creates the pending donation/plan and enqueues
the worker.

**Done when:** a donation submitted in the browser appears on the page once the worker marks it
paid, with the right privacy masking.
**Tests:** system specs for one-time; recurring at 2 and at 36 months; both dedication types
(asserting Recipient's Name is absent for `honor`); all three privacy modes; each currency.
Request specs for create + enqueue + validation failures.

---

## Phase 7 — Hebrew and RTL

Full `he` locale files, `dir="rtl"`, mirrored layout, Hebrew number and date formatting, Hebrew
campaign content rendering, locale switching from both nav and form.

**Done when:** every Phase 5 and 6 system spec passes again under `he`.
**Tests:** the above, plus an i18n completeness spec asserting no missing or unused keys.

---

## Phase 8 — Deploy

Dockerfile, `config/deploy.yml` with MySQL and Redis accessories, Sidekiq as a second role,
DuckDNS domain, Let's Encrypt via the Kamal proxy, seeds on deploy, `.kamal/secrets` from env.
Provision the Ubuntu 26.04 box with Docker first.

**Done when:** the campaign page loads over HTTPS on the DuckDNS domain in both locales, and a
full donate flow works end to end against the live instance.
**Tests:** a smoke checklist in `docs/DEPLOY.md` — page loads, both locales, donation creates,
worker flips it to paid, card appears.
