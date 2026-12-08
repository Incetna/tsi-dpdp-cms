# Container publishing

GitHub Actions builds the public `ggincetna/tsi-dpdp-cms` application image for
`linux/amd64` and `linux/arm64` after `mvn clean verify` on Java 17.

The repository Actions secret `DOCKERHUB_TOKEN` contains a Docker Hub access token
for `ggincetna` with Read & Write permission. Never commit the token.

Pushes to `main` publish `latest`, `main`, and `sha-<full commit>` tags.
Version tags such as `v0.6.1` publish `v0.6.1`, `0.6.1`, `0.6`, and the commit tag;
they do not move `latest`. Pull requests build both architectures without logging
in or pushing. The workflow can also be run manually from the Actions tab.
Use a version tag or digest for deployments requiring a fixed image.

## Incetna Compose setup

From the repository root, configure your runtime values in `.env`, then run:

```sh
docker compose -f docker-compose.incetna.yml pull
docker compose -f docker-compose.incetna.yml up -d
```

This uses `ggincetna/tsi-dpdp-cms:latest` and the standard `postgres:15-alpine`
image. The `db/` directory is mounted read-only for initialization; keep it alongside
the Compose file. No custom database image is required. To select a fixed app
version, set `IMAGE_NAME=ggincetna/tsi-dpdp-cms:<tag>` in `.env`.

The file inherits the original Compose runtime settings and local evaluation
defaults. Configure production secrets, ports, and TLS using the production
deployment guide before production use. It uses the same service names and
volumes as the original Compose file: choose one Compose file for a deployment.
Database initialization only runs with an empty data volume. Existing databases
require migrations to be applied separately. Do not remove a volume to upgrade.

The original `docker-compose.yml` remains available with its upstream image.

The Maven run includes unit tests. Database-dependent JUnit tests skip without
the documented test database environment; this workflow does not run the full
integration or production rehearsal suite. Build contexts include only the WAR,
Dockerfiles, and database scripts.

## Automatic HTTPS

Set `TSI_DOMAIN` when running the installer for Caddy plus production-mode
database TLS and a signing keystore, or run `https.sh` for
an existing installation. See [INSTALL.md](../INSTALL.md) for DNS, firewall,
certificate storage, and production requirements. The HTTPS override removes
public app and database ports. Use `docker compose` in the installed directory
so `.env` selects both Compose files.
