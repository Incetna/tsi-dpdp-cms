# Container publishing

GitHub Actions builds two public images for `linux/amd64` and `linux/arm64`:

- `ggincetna/tsi-dpdp-cms`: Jetty application, after `mvn clean verify` on Java 17.
- `ggincetna/tsi-dpdp-cms-db`: PostgreSQL 15 Alpine plus the versioned `db/` initialization scripts.

Add the repository Actions secret `DOCKERHUB_TOKEN`: a Docker Hub access token
for `ggincetna` with Read & Write permission. Never commit the token.

Pushes to `main` publish `latest`, `main`, and `sha-<full commit>` tags.
Version tags such as `v0.6.1` publish `v0.6.1`, `0.6.1`, `0.6`, and the commit tag;
they do not move `latest`. Pull requests build both architectures without logging
in or pushing. The workflow can also be run manually from the Actions tab.
Use a version tag or digest for deployments requiring a fixed image.

To use the application with the existing Compose file:

```sh
IMAGE_NAME=ggincetna/tsi-dpdp-cms:latest docker compose up -d
```

The existing Compose setup intentionally continues to use upstream PostgreSQL
with a bind mount of `db/`. To use the published database image instead, change
`postgres_db.image` to `ggincetna/tsi-dpdp-cms-db:<matching-tag>` and remove the
`./db:/docker-entrypoint-initdb.d:ro` bind mount (it would hide the bundled scripts).
Supply database credentials and `DB_ENCRYPTION_KEY` at runtime, as in Compose.
The database image contains schema scripts, not data or credentials. Initialization
only runs for a new, empty PostgreSQL data volume; upgrading existing databases
requires applying migrations separately.

The Maven run includes unit tests. Database-dependent JUnit tests skip without
the documented test database environment; this workflow does not run the full
integration or production rehearsal suite. Build contexts include only the WAR,
Dockerfiles, and database scripts.
