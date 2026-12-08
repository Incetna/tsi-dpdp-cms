#!/usr/bin/env bash
# Internal first-install helper. Existing deployments must preserve their keys.
set -euo pipefail
umask 077
cd "${TSI_INSTALL_DIR:?Installer must supply TSI_INSTALL_DIR}"
source_dir="${TSI_PRODUCTION_SOURCE:?Installer must supply deployment source}"
image="${IMAGE_NAME:-ggincetna/tsi-dpdp-cms:latest}"
if [[ -e certs || -e keystore || -e private-ca ]]; then
  echo 'Existing cryptographic material found; refusing to regenerate it.' >&2
  exit 1
fi
docker pull "$image"
docker pull postgres:15-alpine
mkdir -p certs keystore private-ca postgres
# A private CA signs a hostname-bound database certificate. Only its public cert
# is mounted in the app; the CA key remains in the private installation directory.
openssl req -new -x509 -newkey rsa:3072 -sha256 -days 3650 -nodes \
  -subj '/CN=TSI CMS database CA' -keyout private-ca/ca.key -out certs/ca.crt > /dev/null 2>&1
openssl req -new -newkey rsa:3072 -sha256 -nodes -subj '/CN=postgres_db' \
  -keyout certs/server.key -out private-ca/server.csr > /dev/null 2>&1
cat > private-ca/server.ext <<'EXT'
basicConstraints=critical,CA:FALSE
keyUsage=critical,digitalSignature,keyEncipherment
extendedKeyUsage=serverAuth
subjectAltName=DNS:postgres_db
EXT
openssl x509 -req -in private-ca/server.csr -CA certs/ca.crt -CAkey private-ca/ca.key \
  -CAcreateserial -CAserial private-ca/ca.srl -out certs/server.crt -days 825 \
  -sha256 -extfile private-ca/server.ext > /dev/null 2>&1
openssl verify -CAfile certs/ca.crt certs/server.crt > /dev/null
ks_pass="$(openssl rand -hex 32)"
printf '\nTSI_KEYSTORE_PASS=%s\nTSI_KEYSTORE_PATH=/etc/tsi/keystore.p12\nTSI_KEYSTORE_ALIAS=tsi_fiduciary\n' "$ks_pass" >> .env
unset ks_pass
# Password is supplied by a private env file, not a command-line argument.
docker run --rm --user 0 --env-file .env -v "$PWD/keystore:/ks" --entrypoint keytool "$image" \
  -genkeypair -alias tsi_fiduciary -keyalg RSA -keysize 3072 -sigalg SHA256withRSA \
  -dname 'CN=TSI CMS evidence signing' -storetype PKCS12 -keystore /ks/keystore.p12 \
  -storepass:env TSI_KEYSTORE_PASS -keypass:env TSI_KEYSTORE_PASS -validity 3650
# PostgreSQL Alpine uses uid 70; the app runs as Jetty uid 999.
docker run --rm --user 0 -v "$PWD/certs:/certs" -v "$PWD/keystore:/ks" \
  --entrypoint sh postgres:15-alpine -c \
  'chown 70:70 /certs /certs/server.key /certs/server.crt; chmod 755 /certs; chmod 600 /certs/server.key; chmod 644 /certs/server.crt /certs/ca.crt; chown 999:999 /ks /ks/keystore.p12; chmod 750 /ks; chmod 600 /ks/keystore.p12' < /dev/null
cp "$source_dir/docker-compose.production.yml" .
cp "$source_dir/postgres/pg_hba.conf" postgres/
chmod 644 postgres/pg_hba.conf
chmod 755 postgres
python3 - <<'PY'
from pathlib import Path
p=Path('.env');lines=p.read_text().splitlines()
updates={'TSI_DPDP_CMS_ENV':'production','COMPOSE_FILE':'docker-compose.incetna.yml:docker-compose.production.yml'}
lines=[line for line in lines if line.split('=',1)[0] not in updates]
p.write_text('\n'.join(lines+[k+'='+v for k,v in updates.items()])+'\n');p.chmod(0o600)
PY
# Initialize report ownership before dropping privileges; do not start the app yet.
docker compose -f docker-compose.incetna.yml -f docker-compose.production.yml \
  run --rm --no-deps --user 0 --entrypoint sh jetty_app \
  -c 'chown -R 999:999 "$TSI_EXPORT_PATH"' < /dev/null
