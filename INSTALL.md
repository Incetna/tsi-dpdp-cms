# Install and upgrade

The commands below download the latest helper script from `main`. By default,
they deploy the `latest` application image. No commit hash is needed in either URL.

## One-command production install

Point your domain's DNS A record (and AAAA record if using IPv6) to the server.
Allow inbound TCP ports **80 and 443** in the host firewall and cloud security
group. Both ports must be available. Then run, replacing the example hostname:

```sh
curl -fsSL https://raw.githubusercontent.com/Incetna/tsi-dpdp-cms/main/install.sh | \
  TSI_DOMAIN=consent.example.com bash
```

Open `https://consent.example.com/console/setup/init.html` and complete the setup
with the bootstrap token described below. Caddy obtains and renews the public
certificate automatically and redirects HTTP to HTTPS. Certificate issuance
requires working public DNS and reachability; container startup does not confirm
that a certificate has been issued. Check with:

```sh
cd ~/tsi-dpdp-cms
docker compose logs --tail=100 caddy
curl -I https://consent.example.com/console/setup/init.html
```

Caddy forwards requests privately to the app. The HTTPS override removes **all**
published app and PostgreSQL ports and configures the allowed origin and trusted
proxy address. Caddy's certificate state is stored in persistent Docker volumes.
Do not delete those volumes during upgrades. Its Docker subnet defaults to
`172.30.92.0/24`, with Caddy at `172.30.92.2`; if it overlaps your infrastructure,
set `CADDY_PROXY_SUBNET`, `CADDY_PROXY_IP`, and `CADDY_APP_IP` in `.env` to
an unused subnet and two distinct addresses inside it before enabling HTTPS.
The app address defaults to `172.30.92.3`.

Requirements: Docker Compose v2.24.4 or newer, `curl`, `tar`, `openssl`,
`python3`, and a running Docker engine.

Supplying `TSI_DOMAIN` selects the bundled **production** deployment automatically:

- Caddy provides HTTPS and certificate renewal for your domain.
- PostgreSQL uses a private CA and a hostname-bound TLS certificate. The app uses
  `verify-full`, verifying both the CA and the `postgres_db` hostname. Plaintext
  TCP database connections are rejected, and no database port is published.
- A persistent PKCS12 RSA-3072 evidence-signing keystore and random password are
  generated. The app mounts it read-only and runs as Jetty uid 999, with writable
  report-volume ownership configured automatically.
- Strong runtime secrets are generated, production mode is enabled, and the app's
  database-backed health check must pass before installation reports success.
  Production mode enforces MFA for administrator/DPO accounts and disables demo OTP.

This one command configures the bundled database deployment; an external managed
PostgreSQL service still needs its own connection and certificate configuration.
The keystore has a self-signed certificate, not an externally certified legal identity.

After installation, create your administrator using the bootstrap token in `.env`,
then remove that token as described below. Configure your real notification/OTP
provider and application policies before accepting users. DNS and ports 80/443 must
already work for public HTTPS; the installer cannot configure your DNS provider or
cloud firewall. Keep secure off-host backups and monitor disk space and certificates.

The generated database certificate is valid for 825 days, the private CA and signing
certificate for 10 years. Caddy renews the public HTTPS certificate automatically;
the database and signing certificates need planned renewal before expiry. Check
expiry with `openssl x509 -in certs/server.crt -noout -enddate`. Preserve the signing
key and previous public certificates when renewing so old evidence stays verifiable.
Do not regenerate keys by rerunning the installer. The installer refuses existing
installations and cryptographic material.

Production files are `docker-compose.production.yml`, `postgres/pg_hba.conf`,
`certs/`, `private-ca/`, and `keystore/`. `.env` and CA private material are private;
container-owned signing/TLS keys have restricted permissions. Never commit or share
these files. Back up the complete installation and persistent database/report volumes
using appropriately privileged backup tooling. These settings cover the infrastructure
setup; operational backups, recovery testing, and organization-specific policies
remain your responsibility.

## Enable HTTPS on an existing installation

```sh
curl -fsSL https://raw.githubusercontent.com/Incetna/tsi-dpdp-cms/main/https.sh | \
  TSI_DOMAIN=consent.example.com bash
```

For a non-default directory, also pass `TSI_INSTALL_DIR=/path/to/installation`.
This backs up `.env` and existing HTTPS files, downloads the Caddy configuration,
sets the hostname and HTTPS origin, and recreates the stack with the HTTPS override.
It preserves application secrets, database volumes, production overrides, and
application mode. `https.sh` adds HTTPS only; it does not convert an older local-mode
installation to production or regenerate keys. It
replaces existing `Caddyfile` and `docker-compose.https.yml`; review the saved
copies under `backups/https-*` if you had customized them. A custom `COMPOSE_FILE` is rejected for manual
integration so additional production overrides are not discarded. Enabling it briefly
interrupts the app while published ports are removed.

The helper sets `COMPOSE_FILE` in `.env` so normal `docker compose` commands load
both deployment files. Use those commands for HTTPS installations; explicitly
passing only `-f docker-compose.incetna.yml` skips HTTPS and republishes the base
file's app/database ports. The upgrade helper detects and preserves HTTPS files
and certificates automatically.

## Install locally with HTTP

Requires Linux or macOS, a running Docker engine, Docker Compose v2, `curl`,
`tar`, `openssl`, and `python3`. Both AMD64 and ARM64 are supported. For local HTTP, ports 8080 and local
5432 must be available. HTTPS needs Docker Compose v2.24.4 or newer and ports 80/443. Run as the user who can access Docker; no `sudo` is needed
if that user already has access.

```sh
curl -fsSL https://raw.githubusercontent.com/Incetna/tsi-dpdp-cms/main/install.sh | bash
```

The installer creates `~/tsi-dpdp-cms`, downloads the Incetna Compose file and
initialization scripts, generates credentials in a private `.env`, pulls
`ggincetna/tsi-dpdp-cms:latest` and standard `postgres:15-alpine`, then starts them.
It refuses to overwrite an existing installation. Review the script before
running it if preferred. Database data and reports are persisted in Docker volumes.

To select a directory, image tag, or port:

```sh
curl -fsSL https://raw.githubusercontent.com/Incetna/tsi-dpdp-cms/main/install.sh | \
  TSI_INSTALL_DIR="$HOME/cms" TSI_APP_PORT=18080 TSI_DB_PORT=15432 \
  TSI_ORIGIN=http://localhost:18080 IMAGE_NAME=ggincetna/tsi-dpdp-cms:latest bash
```

`TSI_REF` selects the source branch, tag, or commit used for the Compose file and
scripts (default `main`). For a release, use the matching source tag and image
version **once that release has been published**. For example, source `vX.Y.Z`
should accompany image `X.Y.Z`. The pipeline publishes version images when a
`v*` Git tag is pushed; existing application versions are not automatically published.

Open `http://localhost:8080/console/setup/init.html`. Read `TSI_BOOTSTRAP_TOKEN`
from `~/tsi-dpdp-cms/.env` and complete initial administrator setup. Then remove
the `TSI_BOOTSTRAP_TOKEN` line and recreate the application:

```sh
cd ~/tsi-dpdp-cms
docker compose up -d --force-recreate jetty_app
```

The initial configuration uses the application's **local** mode. Before public
production use, follow [the production deployment guide](https://github.com/Incetna/tsi-dpdp-cms/blob/main/docs/guides/production-deployment-guide.md)
for additional production operations, backups, and external-database configuration.
In local HTTP mode, app and database ports bind only to localhost. In HTTPS
mode, only Caddy ports 80/443 are published. Keep `.env` private and back it up securely: its encryption key is
required to read encrypted database values. Never regenerate keys during upgrades.

## Operate

Run these from the installation directory:

```sh
docker compose ps
docker compose logs --tail=100 jetty_app
docker compose stop
docker compose up -d
```

## Upgrade to latest

The upgrade helper additionally requires `python3`. Run:

```sh
curl -fsSL https://raw.githubusercontent.com/Incetna/tsi-dpdp-cms/main/upgrade.sh | bash
```

This upgrades to the current `latest` application image using migration scripts
from `main`. For a published release, select its matching source and image version:

```sh
curl -fsSL https://raw.githubusercontent.com/Incetna/tsi-dpdp-cms/main/upgrade.sh | bash -s -- X.Y.Z
```

Replace `X.Y.Z` with an available release; the helper uses source tag `vX.Y.Z`
and image tag `X.Y.Z`. To select an installation directory:

```sh
curl -fsSL https://raw.githubusercontent.com/Incetna/tsi-dpdp-cms/main/upgrade.sh | \
  TSI_INSTALL_DIR="$HOME/cms" bash -s -- X.Y.Z
```

The helper downloads the target source, checks the migration history, and pulls
the image before stopping the app. It then stops application writes, saves a
PostgreSQL dump and copies of `.env`, Compose, and existing scripts under a private
`backups/<timestamp>` directory, applies newly added SQL scripts in filename order,
and recreates the application. It preserves runtime settings, keys, database and
report volumes, and existing Compose, production, and HTTPS files. Caddy and PostgreSQL are not upgraded by
the application upgrade command.

Review release notes first and allow a maintenance window. Keep an independent,
off-host backup of the database, reports, and any signing keystore; the helper's
local backup includes the database and configuration. For production installations,
`security.tar` also backs up the keystore, CA/TLS files, and database authentication
configuration with restricted file permissions. Report files are not included. Never regenerate encryption keys during an upgrade.

If a release edits/removes an existing migration, inserts one out of order, or
adds a shell migration, the helper stops before downtime and asks for manual
review. Releases requiring Compose changes or a PostgreSQL major upgrade also
need a separate procedure. The helper does not automatically replace customized
Compose settings.

If backup or migration fails, the app stays stopped and the command exits with
an error. Inspect the error and backup before restarting. Successful migrations
are recorded immediately in `db/`; a failed SQL file may have partially applied,
so review its state before retrying. There is no automatic database rollback.
After a successful upgrade, check the console, login, and application workflows.
Container startup alone does not prove application health.

## Upgrading to v0.6.2

v0.6.2 is TSI DPDP CMS v0.6.2 with the Incetna packaging. It adds the database scripts `db/29` to `db/39`,
which the upgrade helper applies. Read the [v0.6.2 release notes](RELEASE_NOTES.md) and the
[upgrade checklist](docs/guides/production-deployment-guide.md#upgrading-to-v062-from-v061) first.

1. **Review the changed `db/20_roles.sql`.** v0.6.2 edits this already-applied script: the built-in roles gain
   `apps:link`, `widget:read` and `widget:write`. For an existing database, `db/31` and `db/33` add the same
   permissions, so the edit needs no separate run. The helper stops on any changed historical script, so record the
   review by replacing the installation's copy before upgrading (the file is not run again):

   ```sh
   cd ~/tsi-dpdp-cms
   curl -fsSL https://raw.githubusercontent.com/Incetna/tsi-dpdp-cms/v0.6.2/db/20_roles.sql -o db/20_roles.sql
   chmod 644 db/20_roles.sql
   ```

2. **Brand name.** New installations show "Incetna CMS". An existing installation keeps its Compose file, so add the
   name to `.env` (at most 12 characters):

   ```sh
   grep -q '^BRAND_NAME=' .env || printf 'BRAND_NAME=Incetna CMS\n' >> .env
   ```

3. **Upgrade:**

   ```sh
   curl -fsSL https://raw.githubusercontent.com/Incetna/tsi-dpdp-cms/main/upgrade.sh | bash -s -- 0.6.2
   ```

4. **Afterwards, in the DPO console:** review and activate each App marked not reviewed under Apps (existing Apps keep
   working meanwhile), and check Settings -> Personas. The next version of each policy must give every purpose a
   `legal_basis_type` and carry the withdrawal, Data Protection Board and DPO contact texts in every language.

## Recovery

The helper records the previous application image ID in the backup directory.
If there were no schema changes, restore the backed-up `.env` and recreate the app
with `docker compose up -d --no-deps jetty_app`.
If using a mutable tag such as `latest`, set `IMAGE_NAME` to the recorded previous
image ID first so the old local image is used. Schema changes may require restoring
the corresponding database backup as well. Restore the matching `db/` history
only when restoring that database. Test recovery against a separate database first.

Never run `docker compose down -v` during upgrades: it deletes persistent data.
Keep PostgreSQL on major version 15 for these application upgrades.
