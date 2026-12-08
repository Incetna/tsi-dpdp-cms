#!/usr/bin/env bash
set -euo pipefail
umask 077
install_dir="${TSI_INSTALL_DIR:-$HOME/tsi-dpdp-cms}"
domain="${TSI_DOMAIN:-${1:-}}"
ref="${TSI_REF:-main}"
# Accept only a hostname, never a URL, port, wildcard, or Caddyfile fragment.
if [[ ${#domain} -gt 253 || ! "$domain" =~ ^([a-zA-Z0-9]([a-zA-Z0-9-]{0,61}[a-zA-Z0-9])?\.)+[a-zA-Z]([a-zA-Z0-9-]{0,61}[a-zA-Z0-9])?$ ]]; then
  echo 'Set TSI_DOMAIN to your hostname, for example consent.example.com (no https:// or path).' >&2
  exit 1
fi
for command in docker curl tar python3; do
  command -v "$command" >/dev/null || { echo "Required command missing: $command" >&2; exit 1; }
done
cd "$install_dir"
test -f .env && test -f docker-compose.incetna.yml || { echo 'Run install.sh first.' >&2; exit 1; }
mkdir .upgrade.lock 2>/dev/null || { echo "Another deployment change may be running (.upgrade.lock exists)." >&2; exit 1; }
scratch=""
trap '[[ -z "$scratch" ]] || rm -rf "$scratch"; rmdir .upgrade.lock' EXIT
scratch="$(mktemp -d)"
source_dir="${TSI_HTTPS_SOURCE:-}"
if [[ -z "$source_dir" ]]; then
  curl --fail --silent --show-error --location --proto '=https' --tlsv1.2 \
    "https://github.com/Incetna/tsi-dpdp-cms/archive/${ref}.tar.gz" -o "$scratch/source.tar.gz"
  mkdir "$scratch/source"
  tar -xzf "$scratch/source.tar.gz" --strip-components=1 -C "$scratch/source"
  source_dir="$scratch/source"
fi
python3 - "$domain" "$scratch/env" <<'PY'
import pathlib,sys,os
p=pathlib.Path('.env'); lines=p.read_text().splitlines()
current=next((line.split('=',1)[1] for line in lines if line.startswith('COMPOSE_FILE=')), '')
if current not in ('', 'docker-compose.incetna.yml', 'docker-compose.incetna.yml:docker-compose.https.yml',
                   'docker-compose.incetna.yml:docker-compose.production.yml',
                   'docker-compose.incetna.yml:docker-compose.production.yml:docker-compose.https.yml'):
    sys.exit('Custom COMPOSE_FILE detected. Integrate docker-compose.https.yml with your existing overrides manually.')
files=['docker-compose.incetna.yml']
if pathlib.Path('docker-compose.production.yml').is_file(): files.append('docker-compose.production.yml')
files.append('docker-compose.https.yml')
updates={'DOMAIN':sys.argv[1], 'ALLOWED_ORIGINS':'https://'+sys.argv[1],
         'COMPOSE_FILE':':'.join(files)}
for key in ('CADDY_PROXY_SUBNET','CADDY_PROXY_IP','CADDY_APP_IP','CADDY_HTTP_PORT','CADDY_HTTPS_PORT'):
    if key in os.environ: updates[key]=os.environ[key]
lines=[line for line in lines if line.split('=',1)[0] not in updates]
pathlib.Path(sys.argv[2]).write_text('\n'.join(lines+[k+'='+v for k,v in updates.items()])+'\n')
PY
# Validate before changing the current deployment. Older Compose fails here safely.
compose=(docker compose --env-file "$scratch/env" -f docker-compose.incetna.yml)
if [[ -f docker-compose.production.yml ]]; then compose+=(-f docker-compose.production.yml); fi
"${compose[@]}" -f "$source_dir/docker-compose.https.yml" config --quiet
backup_dir="backups/https-$(date -u +%Y%m%dT%H%M%SZ)-$$"
mkdir -p "$backup_dir"
cp .env "$backup_dir/"
for file in Caddyfile docker-compose.https.yml; do
  if [[ -f "$file" ]]; then cp "$file" "$backup_dir/"; fi
done
cp "$source_dir/Caddyfile" .
cp "$source_dir/docker-compose.https.yml" .
cp "$scratch/env" .env
chmod 600 .env
compose=(docker compose -f docker-compose.incetna.yml)
if [[ -f docker-compose.production.yml ]]; then compose+=(-f docker-compose.production.yml); fi
compose+=(-f docker-compose.https.yml)
"${compose[@]}" pull
"${compose[@]}" up -d --wait --wait-timeout 180 < /dev/null
printf 'HTTPS configured for https://%s\n' "$domain"
printf 'Point DNS to this server and allow inbound TCP 80/443. Certificate issuance may take a moment.\n'
printf 'View certificate status with: docker compose logs --tail=100 caddy\n'
printf 'Existing application mode and signing configuration are preserved; see INSTALL.md for production setup.\n'
