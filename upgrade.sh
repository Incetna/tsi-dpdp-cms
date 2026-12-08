#!/usr/bin/env bash
set -euo pipefail
umask 077
export LC_ALL=C
install_dir="${TSI_INSTALL_DIR:-$HOME/tsi-dpdp-cms}"
version="${1:-${TSI_VERSION:-latest}}"
if [[ "$version" == latest ]]; then
  ref="${TSI_REF:-main}"
  image="${IMAGE_NAME:-ggincetna/tsi-dpdp-cms:latest}"
else
  ref="${TSI_REF:-v${version#v}}"
  image="${IMAGE_NAME:-ggincetna/tsi-dpdp-cms:${version#v}}"
fi
for command in docker curl tar python3; do
  command -v "$command" >/dev/null || { echo "Required command missing: $command" >&2; exit 1; }
done
cd "$install_dir"
test -f .env && test -d db && test -f docker-compose.incetna.yml || {
  echo 'Installation files missing. Run install.sh first.' >&2; exit 1;
}
compose=(docker compose -f docker-compose.incetna.yml)
if [[ -f docker-compose.production.yml ]]; then compose+=(-f docker-compose.production.yml); fi
if [[ -f docker-compose.https.yml ]]; then compose+=(-f docker-compose.https.yml); fi
"${compose[@]}" config --quiet
mkdir .upgrade.lock 2>/dev/null || { echo "Another upgrade may be running (.upgrade.lock exists)." >&2; exit 1; }
scratch=""
trap '[[ -z "$scratch" ]] || rm -rf "$scratch"; rmdir .upgrade.lock' EXIT
scratch="$(mktemp -d)"
curl --fail --silent --show-error --location --proto '=https' --tlsv1.2 \
  "https://github.com/Incetna/tsi-dpdp-cms/archive/${ref}.tar.gz" -o "$scratch/source.tar.gz"
mkdir "$scratch/source"
tar -xzf "$scratch/source.tar.gz" --strip-components=1 -C "$scratch/source"
# Reject ambiguous historical changes before touching the running installation.
python3 - "$scratch/source" "$scratch/migrations" <<'PY'
import pathlib,sys
source=pathlib.Path(sys.argv[1]); old=pathlib.Path('db'); new=source/'db'
if not (source/'docker-compose.incetna.yml').is_file() or not new.is_dir():
    sys.exit('Target release has no supported deployment files.')
prior=sorted(p for p in old.iterdir() if p.is_file())
for p in prior:
    q=new/p.name
    if not q.is_file() or p.read_bytes()!=q.read_bytes():
        sys.exit(f'Historical database script changed: {p.name}. Review the release migration instructions before proceeding.')
added=sorted(p for p in new.iterdir() if p.is_file() and not (old/p.name).exists())
for p in added:
    if p.suffix!='.sql' or (prior and p.name<=prior[-1].name):
        sys.exit(f'Migration requires manual review: {p.name}. No application changes have been made.')
pathlib.Path(sys.argv[2]).write_text(''.join(p.name+'\n' for p in added))
PY
# Pull first: an unavailable version must not cause downtime.
docker pull "$image"
backup_dir="backups/$(date -u +%Y%m%dT%H%M%SZ)-$$"
mkdir -p "$backup_dir"
cp .env docker-compose.incetna.yml "$backup_dir/"
for file in Caddyfile docker-compose.https.yml docker-compose.production.yml; do
  if [[ -f "$file" ]]; then cp "$file" "$backup_dir/"; fi
done
cp -R db "$backup_dir/"
if [[ -f docker-compose.production.yml ]]; then
  # Read uid-owned private files as container root; the host archive stays mode 600.
  docker run --rm --user 0 -v "$PWD:/deployment:ro" --entrypoint tar postgres:15-alpine \
    -C /deployment -cf - keystore certs private-ca postgres > "$backup_dir/security.tar" < /dev/null
fi
docker inspect tsi_dpdp_cms_server --format '{{.Image}}' > "$backup_dir/previous-image-id"
"${compose[@]}" stop jetty_app
# The app stays stopped if backup/migration fails, so writes cannot race recovery.
# Expand database variables inside the container.
# shellcheck disable=SC2016
"${compose[@]}" exec -T postgres_db \
  sh -c 'pg_dump -U "$POSTGRES_USER" -d "$POSTGRES_DB" -Fc' > "$backup_dir/database.dump" < /dev/null
while IFS= read -r migration; do
  [[ -n "$migration" ]] || continue
  printf 'Applying %s\n' "$migration"
  # shellcheck disable=SC2016 # Variables belong to the database container.
  "${compose[@]}" exec -T postgres_db \
    sh -c 'psql -v ON_ERROR_STOP=1 -U "$POSTGRES_USER" -d "$POSTGRES_DB"' \
    < "$scratch/source/db/$migration"
  # Record each successful migration immediately for safe retry after a later failure.
  cp "$scratch/source/db/$migration" "db/$migration"
  chmod 644 "db/$migration"
done < "$scratch/migrations"
# Preserve runtime values, keys, service settings, and volume mappings.
python3 - "$image" <<'PY'
import pathlib,sys
p=pathlib.Path('.env'); lines=p.read_text().splitlines()
lines=[line for line in lines if not line.startswith('IMAGE_NAME=')]
lines.append('IMAGE_NAME='+sys.argv[1]);
if not any(line.startswith('COMPOSE_FILE=') for line in lines):
    lines.append('COMPOSE_FILE=docker-compose.incetna.yml')
p.write_text('\n'.join(lines)+'\n');p.chmod(0o600)
PY
if [[ -f "$scratch/source/INSTALL.md" ]]; then cp "$scratch/source/INSTALL.md" INSTALL.md; fi
printf '%s\n' "$ref" > installed-source-ref
"${compose[@]}" up -d --no-deps --wait --wait-timeout 180 jetty_app
printf 'Upgraded application to %s\nDatabase and configuration backup: %s/%s\n' "$image" "$install_dir" "$backup_dir"
printf 'Check the console and login. Read INSTALL.md for recovery and production backup guidance.\n'
