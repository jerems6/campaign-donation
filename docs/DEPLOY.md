# DEPLOY.md

Runbook for deploying the campaign donation page to a single EC2 box with Kamal 2
(`DECISIONS.md` D-12). Written to be followed by somebody who has not read the rest of the repo.

Everything the deploy needs is either in `config/deploy.yml` or in the environment. Nothing
secret is committed — the repo is public.

**What ends up running:** four containers on one host. `campaign-donation-web` (Puma),
`campaign-donation-sidekiq` (the worker), `campaign-donation-mysql` and `campaign-donation-redis`,
plus `kamal-proxy` in front terminating TLS.

---

## 1. Why the pieces are the way they are

Three of the choices below look like ceremony and are not. If you are short of time, these are the
ones worth reading.

**The Sidekiq role is load-bearing, not a nice-to-have.** `ProcessDonationJob` is what moves a
donation `pending → paid` (D-03, D-08), and only paid donations count toward the progress bar, the
donor count and the card list (D-13). Deploy the web role alone and the app accepts a donation and
then shows nothing at all — no card, no movement — which looks like a broken page rather than a
missing process. The same worker also runs `sidekiq-cron`, which drives `FetchExchangeRatesJob`
from `config/schedule.yml` (D-04).

**The image is built for `linux/amd64` explicitly** (`builder.arch` in `config/deploy.yml`). D-12
targets an amd64 instance and this is most likely being built on an arm64 Mac. Without that line
the build succeeds, the push succeeds, and the container dies on the host with
`exec /rails/bin/docker-entrypoint: exec format error` — which reads like a broken entrypoint
rather than a wrong CPU.

**Three volumes, and every one of them is the difference between a demo and a reset.** MySQL and
Redis are Kamal accessories; an accessory without a volume keeps its data inside its container, so
any redeploy drops it. Seeds are idempotent so the campaign would come back — the donations
somebody made during the demo would not. The third volume is `storage/`: Active Storage runs on the
local disk service (D-10) and the seeded cover images are blobs on it, so without a volume the
campaign page serves broken images after the first redeploy. `db:seed` does **not** repair that —
seeds key blobs on filename plus checksum and skip an image that is already attached, so the
records outlive the bytes.

---

## 2. The instance

| | |
|---|---|
| AMI | `ubuntu-resolute-26.04-amd64-server-20260604` (D-12) |
| Architecture | **amd64** — must match `builder.arch` in `config/deploy.yml` |
| Instance type | `t3.small` (2 GB) minimum. A 1 GB instance **does** run this stack, but only with a swap file: measured on the live box, the four containers settle at ~585 MB resident plus **617 MB of swap in use**, so a swapless 1 GB box is an OOM kill waiting for the first bit of traffic. If you are stuck on 1 GB, add swap before the first deploy: `sudo fallocate -l 1G /swapfile && sudo chmod 600 /swapfile && sudo mkswap /swapfile && sudo swapon /swapfile`, then add it to `/etc/fstab` — and note that the swap file costs a further 1 GB of the root volume |
| Storage | **20 GB gp3, and this is a hard floor rather than a recommendation.** Measured on the live box: `mysql:8.4` is 1.12 GB on disk, the app image 868 MB, `kamal-proxy` 151 MB and `redis:7-alpine` 58 MB — 2.2 GB of images before a single row is written, none of it reclaimable because all four are in use. Add Ubuntu, Docker itself and a swap file and an 8 GB root volume lands at **96–99% full after two deploys**, which is where MySQL starts failing writes. Kamal also keeps the previous app image for rollback, so budget another ~870 MB |
| Key pair | an SSH key you hold; you will need it for every Kamal command |

### Security group

| Port | Source | Why |
|---|---|---|
| 22 | your IP | SSH. Kamal drives Docker over this connection |
| 80 | `0.0.0.0/0` | Let's Encrypt HTTP-01 validation, and the redirect to HTTPS |
| 443 | `0.0.0.0/0` | the site |

**Nothing else, and in particular not 3306 or 6379.** MySQL and Redis are published to
`127.0.0.1` only (see the `port:` lines under `accessories:`), so they are reachable from the host
itself for debugging and not from the internet. Opening those ports would expose a root MySQL to
the world.

---

## 3. Docker on the host

Kamal installs and manages everything else, but it does not install Docker.

```bash
ssh -i ~/.ssh/your-key.pem ubuntu@<INSTANCE_IP>

# Docker's own convenience script; the Ubuntu repo package lags.
curl -fsSL https://get.docker.com | sudo sh

# Kamal connects as `ubuntu` and talks to the Docker socket directly. It does
# not use sudo, so this group membership is required, not a convenience.
sudo usermod -aG docker ubuntu

exit   # log out and back in for the group to take effect
```

Verify before going further — this exact command is what Kamal will run:

```bash
ssh -i ~/.ssh/your-key.pem ubuntu@<INSTANCE_IP> 'docker version'
```

If that prints a server version without `sudo`, the host is ready.

---

## 4. DuckDNS

Kamal's proxy requests a Let's Encrypt certificate over HTTP-01, so **DNS must resolve to the
instance before the first deploy**. A deploy against a name that does not resolve fails at
certificate issuance, and Let's Encrypt rate-limits repeated failures.

1. Sign in at <https://www.duckdns.org> and create a subdomain, e.g. `orange-garden`.
2. Set its IP to the instance's public IPv4 address.
3. Copy the account token — you need it only if you want the box to update its own record.
4. Confirm it has propagated before deploying:

```bash
dig +short orange-garden.duckdns.org       # must print the instance IP
```

**An EC2 public IP changes when the instance is stopped and started.** Either allocate an Elastic
IP, or re-point DuckDNS after every restart. The cheap alternative is a cron entry on the host:

```bash
# crontab -e, as ubuntu
*/5 * * * * curl -s "https://www.duckdns.org/update?domains=orange-garden&token=<TOKEN>&ip=" >/dev/null
```

An empty `ip=` tells DuckDNS to use the source address of the request, which is the instance.

---

## 5. Environment Kamal expects

`config/deploy.yml` and `.kamal/secrets` read **everything** from the environment, so a fork
deploys somewhere else without editing either file. Put these in a `.env` in the project root —
`.gitignore` already excludes `/.env*` — and source it before deploying.

| Variable | What it is |
|---|---|
| `KAMAL_HOST` | the instance's public IP or DNS name |
| `KAMAL_DOMAIN` | the DuckDNS hostname, e.g. `orange-garden.duckdns.org` |
| `KAMAL_SSH_USER` | optional; defaults to `ubuntu` |
| `KAMAL_REGISTRY_USERNAME` | your Docker Hub username. Also forms the image name, `<username>/campaign-donation` |
| `KAMAL_REGISTRY_PASSWORD` | a Docker Hub **access token**, not the account password |
| `RAILS_MASTER_KEY` | the contents of `config/master.key`. Gitignored, never committed (D-12). Without it the container cannot decrypt credentials and Rails refuses to boot |
| `MYSQL_ROOT_PASSWORD` | chosen once, at first boot. `.kamal/secrets` derives `DB_PASSWORD` from it so the app and the database cannot drift apart |

```bash
cat > .env <<'EOF'
KAMAL_HOST=203.0.113.10
KAMAL_DOMAIN=orange-garden.duckdns.org
KAMAL_REGISTRY_USERNAME=yourdockerhubuser
KAMAL_REGISTRY_PASSWORD=dckr_pat_...
RAILS_MASTER_KEY=...
MYSQL_ROOT_PASSWORD=...
EOF

set -a; source .env; set +a
```

`MYSQL_ROOT_PASSWORD` is the one to write down. The official MySQL image only applies it when it
**initialises an empty data directory**; once the `campaign_donation_mysql` volume exists, changing
the variable changes what the app sends and not what the database expects, and the app fails to
connect with `Access denied for user 'root'`. §8 has the recovery.

Check the whole thing parses and resolves before touching the host:

```bash
kamal config
```

---

## 6. First deploy

**Kamal builds from git, not from your working directory.** The image version is the current commit
SHA, so uncommitted changes are not deployed. Commit first.

```bash
set -a; source .env; set +a

kamal setup
```

`kamal setup` is the first-run form of `kamal deploy`: it installs Docker if missing, boots
`kamal-proxy`, boots the MySQL and Redis accessories, builds and pushes the image, and starts both
roles. Expect 5–10 minutes, most of it the first image build.

Schema and seeds need no separate step. `bin/docker-entrypoint` runs `db:prepare` and `db:seed`
before Puma binds its port, in the **web** container only — see the comments in that file for why
it is there rather than in a Kamal hook, and why the Sidekiq role must not also run it.

If the proxy cannot get a certificate, the app is usually fine and DNS is not:

```bash
kamal proxy logs | tail -50
dig +short "$KAMAL_DOMAIN"
```

---

## 7. Smoke checklist

Run these against the live host after the first deploy and after any redeploy. This is the list
`PHASES.md` Phase 8 asks for.

```bash
# 1. Root redirects to the canonical campaign URL (D-13), and it renders.
curl -sI "https://$KAMAL_DOMAIN/" | head -3
curl -s "https://$KAMAL_DOMAIN/en/ils/campaigns/orange-garden" | grep -o 'The Orange Garden' | head -1

# 2. Hebrew content renders at the he URL. Chrome stays English and the layout
#    stays LTR — Phase 7 owns RTL, so that is expected, not a fault.
curl -s "https://$KAMAL_DOMAIN/he/ils/campaigns/orange-garden" | grep -c 'הגן הכתום'

# 3. TLS is valid and issued by Let's Encrypt.
echo | openssl s_client -connect "$KAMAL_DOMAIN:443" -servername "$KAMAL_DOMAIN" 2>/dev/null \
  | openssl x509 -noout -issuer -subject -dates

# 4. Health endpoint.
curl -s -o /dev/null -w '%{http_code}\n' "https://$KAMAL_DOMAIN/up"

# 5. Logs are clean.
kamal app logs -r web | tail -30
kamal app logs -r sidekiq | tail -30
```

**Every `kamal app exec` below carries `-r web`, and leaving it off is a real mistake rather than
a stylistic one.** Without a role filter Kamal runs the command on *every* role — so the "create one
donation" step silently creates two, one from the web container and one from the Sidekiq container,
and the page then shows two cards for a checklist that asked for one. Found by leaving it off.

**6. A donation moves through the live worker.** There is no form yet (Phase 6), so create one by
hand. Note `donor_phone` is required (D-06 step 2).

```bash
kamal app exec -r web --reuse "bin/rails runner '
  c = Campaign.find_by!(slug: \"orange-garden\")
  d = Donation.create!(campaign: c, amount_minor: 25_000, currency: \"ILS\",
        donor_email: \"smoke@example.com\", donor_first_name: \"Smoke\",
        donor_last_name: \"Test\", donor_phone: \"+972500000000\",
        privacy: \"public_donation\", scheduled_on: Date.current)
  puts \"created #{d.id} #{d.status}\"'"

sleep 10

kamal app exec -r web --reuse "bin/rails runner '
  d = Donation.find_by!(donor_email: \"smoke@example.com\")
  puts \"status=#{d.status}\"'"
```

`status=paid` means the live worker picked the job up. The progress figures and one card should now
be on the page. Then remove it, so the demo starts from zero:

```bash
kamal app exec -r web --reuse "bin/rails runner '
  Donation.where(donor_email: \"smoke@example.com\").destroy_all
  puts \"remaining: #{Donation.count}\"'"
```

**7. A second deploy does not wipe anything.** Redeploy and confirm the counts are unchanged and
the cover images still serve:

```bash
kamal deploy
kamal app exec -r web --reuse "bin/rails runner '
  puts \"campaigns=#{Campaign.count} contents=#{CampaignContent.count} \
tiers=#{AmountTier.count} rates=#{ExchangeRate.count} \
blobs=#{ActiveStorage::Blob.count} attachments=#{ActiveStorage::Attachment.count}\"'"
```

Expected, and unchanged from Phase 1's verified seed state: `campaigns=1 contents=2 tiers=5
rates=4 blobs=2 attachments=4`. If `blobs` climbed, seeding is no longer idempotent. If the cover
images 404, the `storage` volume is missing.

**One expected non-failure.** Three images *inside* the campaign body are served by `jgive.com` and
not by this host. That is a stated exception in D-10, not a broken deploy.

---

## 8. Day-to-day

```bash
kamal deploy                 # build, push, restart both roles
kamal app logs -r web -f     # or the `logs` alias
kamal app logs -r sidekiq -f # or `worker-logs`
kamal console                # rails console in a fresh container
kamal shell                  # bash in a fresh container
kamal dbc                    # mysql client against the accessory
kamal seed                   # re-run db:seed by hand
kamal rollback [VERSION]     # back to a previous image
kamal app details            # what is running
```

**Redeploying after Phases 5–7 land.** Nothing here changes. Those phases are front end, form and
RTL — Vue components, stylesheets, locale files, and for Phase 6 a controller and routes. All of it
is inside the image, so the whole procedure is:

```bash
git checkout main && git pull
set -a; source .env; set +a
kamal deploy
```

The accessories are not touched, the volumes are not touched, and the database is not reloaded.
Only run `kamal setup` again if you have rebuilt the host. Two things to check afterwards, because
they are what a later phase can change: `kamal app logs -r web` for asset errors (a Vite build
failure fails the image build, so this should not reach the host), and — once Phase 6 lands the
form — the smoke checklist's donation step through the browser rather than through `runner`.

**Rotating the MySQL password.** Changing `MYSQL_ROOT_PASSWORD` does not change what the existing
data volume expects; the app just starts failing to connect. Either change it inside the database
first (`kamal dbc`, then `ALTER USER 'root'@'%' IDENTIFIED BY '...'`), or accept the reset and
remove the volume:

```bash
kamal accessory remove mysql
ssh "$KAMAL_SSH_USER@$KAMAL_HOST" 'docker volume rm campaign_donation_mysql'
kamal accessory boot mysql
kamal deploy   # entrypoint re-runs db:prepare and db:seed
```

That is a full data loss for donations. The campaign comes back from seeds.

**The demo can force a failed charge.** `ALLOW_PAYMENT_OUTCOME_OVERRIDE` is `true` on this deploy
(D-08, recorded in D-12), so `?payment_outcome=failed` on a donate request makes the simulated
charge fail. It is a deliberate choice for a demo box, not a leftover: without it the failed branch
of the payment simulation cannot be shown at all, and the app touches no real money (D-00).

---

## 9. Troubleshooting

| Symptom | Cause |
|---|---|
| `exec format error` on container start | image built for the wrong architecture. Check `builder.arch: amd64` and rebuild with `kamal deploy` |
| Proxy never gets a certificate | `KAMAL_DOMAIN` does not resolve to the host yet, or port 80 is closed in the security group |
| `Access denied for user 'root'` | `MYSQL_ROOT_PASSWORD` does not match what the existing volume was initialised with. See §8 |
| Cover images 404 after a redeploy | the `storage` volume is missing from `config/deploy.yml` |
| Donations stay `pending` for ever | the Sidekiq role is not running. `kamal app details`, then `kamal app boot -r sidekiq` |
| `libmariadb.so.3: cannot open shared object file` | the final image stage lost its runtime MySQL library. See the `Dockerfile` base stage |
| Healthcheck fails but the app looks fine | `config.assume_ssl` is what stops `force_ssl` answering the proxy's plain-HTTP `/up` with a 301. Do not remove it |
| Kamal deploys code you did not write | Kamal builds from the current **commit**, not the working tree. Commit first |
| A checklist step creates two of everything | `kamal app exec` runs on **every** role unless you pass `-r web`. See §7 |
| MySQL errors on write, deploys fail late | root volume full. `df -h /` — if it is above ~95%, grow the EBS volume and then `sudo growpart /dev/nvme0n1 1 && sudo resize2fs /dev/root`, both online and non-destructive. `docker system prune -af` reclaims nothing here: all four images are in use |
