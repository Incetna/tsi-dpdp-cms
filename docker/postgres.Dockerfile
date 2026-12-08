# Initialization runs only when PostgreSQL starts with an empty data directory.
FROM postgres:15-alpine
COPY db/ /docker-entrypoint-initdb.d/
