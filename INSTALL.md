# Install and upgrade

## Quick install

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

## Upgrade

Do not rerun the installer. Upgrades preserve `.env`, encryption keys, database
volumes, and report volumes. Read the target release notes and plan a maintenance
window first. Prefer a published immutable version or digest over `latest`.

1. Record the current application image digest and back up the database, `.env`,
   reports, and any keystore. Store backups securely outside the installation.

   ```sh
   cd ~/tsi-dpdp-cms
   docker inspect tsi_dpdp_cms_server --format '{{.Image}}'
   docker compose -f docker-compose.incetna.yml exec -T postgres_db \
     sh -c 'pg_dump -U "$POSTGRES_USER" -d "$POSTGRES_DB" -Fc' > cms-before-upgrade.dump
   ```

2. Download and review the target source release and its migration instructions.
   Stop application writes during migrations:

   ```sh
   docker compose -f docker-compose.incetna.yml stop jetty_app
   ```

   **Existing database volumes do not rerun `db/` initialization scripts.** Apply
   only migrations required between your installed release and the target, in the
   documented order, using `psql` with `ON_ERROR_STOP=1`. Do not blindly replay all
   scripts. A particular required SQL migration can be applied like this:

   ```sh
   docker compose -f docker-compose.incetna.yml exec -T postgres_db \
     sh -c 'psql -v ON_ERROR_STOP=1 -U "$POSTGRES_USER" -d "$POSTGRES_DB"' \
     < /path/to/reviewed-required-migration.sql
   ```

   Preserve the database's `app.enc_key` and `.env` encryption key. If a release
   has no documented upgrade path, validate its migrations against a restored
   backup before upgrading the live database.

3. Edit only `IMAGE_NAME` in `.env` to the published target, for example
   `ggincetna/tsi-dpdp-cms:X.Y.Z` (replace `X.Y.Z` with an available version).
   Review and apply any required Compose changes from that release, preserving
   your environment settings and volume names. Then:

   ```sh
   docker compose -f docker-compose.incetna.yml pull jetty_app
   docker compose -f docker-compose.incetna.yml up -d --no-deps jetty_app
   docker compose -f docker-compose.incetna.yml logs --tail=100 jetty_app
   ```

4. Check the console, login, and application workflows. If there were no schema
   changes, you can roll back by restoring the old `IMAGE_NAME` and recreating the
   application. Schema changes may require restoring the matching database backup
   as well; changing the image alone is not a database rollback.

Never run `docker compose down -v` during an upgrade: it deletes persistent data.
Keep PostgreSQL on major version 15 for these app upgrades. A PostgreSQL major
version upgrade needs a separate database migration plan.
