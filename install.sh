#!/usr/bin/env bash
set -euo pipefail
umask 077

# Override these before piping to bash, or export them in your shell.
install_dir="${TSI_INSTALL_DIR:-$HOME/tsi-dpdp-cms}"
ref="${TSI_REF:-main}"
image="${IMAGE_NAME:-ggincetna/tsi-dpdp-cms:latest}"
domain="${TSI_DOMAIN:-${1:-}}"
if [[ -n "$domain" ]] && [[ ${#domain} -gt 253 || ! "$domain" =~ ^([a-zA-Z0-9]([a-zA-Z0-9-]{0,61}[a-zA-Z0-9])?\.)+[a-zA-Z]([a-zA-Z0-9-]{0,61}[a-zA-Z0-9])?$ ]]; then
  echo 'TSI_DOMAIN must be a hostname, for example consent.example.com.' >&2
  exit 1
fi
for command in docker curl tar openssl python3; do
  command -v "$command" >/dev/null || { echo "Required command missing: $command" >&2; exit 1; }
done
docker compose version >/dev/null
docker info >/dev/null
if [[ -e "$install_dir/.env" || -e "$install_dir/docker-compose.incetna.yml" ]]; then
  echo "An installation already exists at $install_dir. See INSTALL.md for upgrades; refusing to overwrite it." >&2
  exit 1
fi
scratch="$(mktemp -d)"
trap 'rm -rf "$scratch"' EXIT
curl --fail --silent --show-error --location --proto '=https' --tlsv1.2 \
  "https://github.com/Incetna/tsi-dpdp-cms/archive/${ref}.tar.gz" -o "$scratch/source.tar.gz"
mkdir "$scratch/source"
tar -xzf "$scratch/source.tar.gz" --strip-components=1 -C "$scratch/source"
test -f "$scratch/source/docker-compose.incetna.yml"
test -d "$scratch/source/db"
mkdir -p "$install_dir"
install_dir="$(cd "$install_dir" && pwd)"
cp "$scratch/source/docker-compose.incetna.yml" "$install_dir/"
cp -R "$scratch/source/db" "$install_dir/"
# Public initialization scripts must be readable by PostgreSQL uid 70 on Linux.
find "$install_dir/db" -type d -exec chmod 755 {} +
find "$install_dir/db" -type f -exec chmod 644 {} +
cp "$scratch/source/INSTALL.md" "$install_dir/"
cat > "$install_dir/.env" <<ENV
COMPOSE_FILE=docker-compose.incetna.yml
IMAGE_NAME=$image
POSTGRES_DB=tsi_cms
POSTGRES_USER=tsi_admin
POSTGRES_PASSWD=$(openssl rand -hex 32)
DB_ENCRYPTION_KEY=$(openssl rand -hex 32)
JWT_SECRET=$(openssl rand -hex 48)
TSI_LOOKUP_SALT=$(openssl rand -hex 32)
TSI_BOOTSTRAP_TOKEN=$(openssl rand -hex 32)
TSI_DPDP_CMS_ENV=local
DB_PORT_MAP=127.0.0.1:${TSI_DB_PORT:-5432}:5432
APP_PORT_MAP=127.0.0.1:${TSI_APP_PORT:-8080}:8080
ALLOWED_ORIGINS=${TSI_ORIGIN:-http://localhost:8080}
ENV
chmod 600 "$install_dir/.env"
printf '%s\n' "$ref" > "$install_dir/installed-source-ref"
cd "$install_dir"
if [[ -n "$domain" ]]; then
  TSI_INSTALL_DIR="$install_dir" TSI_PRODUCTION_SOURCE="$scratch/source" IMAGE_NAME="$image" \
    bash "$scratch/source/production.sh" < /dev/null
  TSI_DOMAIN="$domain" TSI_INSTALL_DIR="$install_dir" TSI_HTTPS_SOURCE="$scratch/source" \
    bash "$scratch/source/https.sh" < /dev/null
else
  docker compose -f docker-compose.incetna.yml config --quiet
  docker compose -f docker-compose.incetna.yml pull
  docker compose -f docker-compose.incetna.yml up -d --wait --wait-timeout 180 < /dev/null
fi
printf '\nInstalled in %s\n' "$install_dir"
origin="${TSI_ORIGIN:-http://localhost:8080}"
if [[ -n "$domain" ]]; then origin="https://$domain"; fi
printf 'Open %s/console/setup/init.html once the application is ready.\n' "$origin"
printf 'Use TSI_BOOTSTRAP_TOKEN from %s/.env for initial setup, then remove it and recreate the app container.\n' "$install_dir"
printf 'Read %s/INSTALL.md before production use or upgrades.\n' "$install_dir"
