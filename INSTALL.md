# Install and upgrade

Both commands below download the latest helper script from `main`. By default,
they deploy the `latest` application image. No commit hash is needed in either URL.

## Install latest

Requires Linux or macOS, a running Docker engine, Docker Compose v2, `curl`,
`tar`, and `openssl`. Both AMD64 and ARM64 are supported. Ports 8080 and local
5432 must be available. Run as the user who can access Docker; no `sudo` is needed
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
docker compose -f docker-compose.incetna.yml up -d --force-recreate jetty_app
```

The initial configuration uses the application's **local** mode. Before public
production use, follow [the production deployment guide](https://github.com/Incetna/tsi-dpdp-cms/blob/main/docs/guides/production-deployment-guide.md)
for HTTPS, production mode, signing keystore, origins, backups, and network settings.
The application port is published on the host; the database port binds only to
localhost. Keep `.env` private and back it up securely: its encryption key is
required to read encrypted database values. Never regenerate keys during upgrades.

## Operate

Run these from the installation directory:

```sh
docker compose -f docker-compose.incetna.yml ps
docker compose -f docker-compose.incetna.yml logs --tail=100 jetty_app
docker compose -f docker-compose.incetna.yml stop
docker compose -f docker-compose.incetna.yml up -d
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
report volumes, and the existing Compose file. PostgreSQL itself is not upgraded.

Review release notes first and allow a maintenance window. Keep an independent,
off-host backup of the database, reports, and any signing keystore; the helper's
local backup includes the database and configuration, **not report files or the
keystore**. Never regenerate encryption keys during an upgrade.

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

## Recovery

The helper records the previous application image ID in the backup directory.
If there were no schema changes, restore the backed-up `.env` and recreate the app
with `docker compose -f docker-compose.incetna.yml up -d --no-deps jetty_app`.
If using a mutable tag such as `latest`, set `IMAGE_NAME` to the recorded previous
image ID first so the old local image is used. Schema changes may require restoring
the corresponding database backup as well. Restore the matching `db/` history
only when restoring that database. Test recovery against a separate database first.

Never run `docker compose down -v` during upgrades: it deletes persistent data.
Keep PostgreSQL on major version 15 for these application upgrades.
