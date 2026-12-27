#!/usr/bin/env bash
# One-time (idempotent) local bootstrap so `make up` can run on a fresh clone.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
DOMAIN="${DOMAIN:-webhemi.local}"
P12="$ROOT/webhemi-php/var/certs/${DOMAIN}.p12"

need() {
  local cmd="$1"
  if ! command -v "$cmd" >/dev/null 2>&1; then
    echo "[setup] missing required command: $cmd" >&2
    exit 1
  fi
}

need git
need node
need npm
need php
need composer
need openssl
need symfony

cd "$ROOT"

if [[ ! -f "$ROOT/webhemi-ui/package.json" || ! -f "$ROOT/webhemi-php/composer.json" ]]; then
  echo "[setup] initializing git submodules..."
  git submodule update --init --recursive
fi

if [[ ! -f "$ROOT/webhemi-ui/package.json" || ! -f "$ROOT/webhemi-php/composer.json" ]]; then
  echo "[setup] webhemi-ui or webhemi-php is still missing after submodule update." >&2
  exit 1
fi

echo "[setup] npm install (webhemi-ui)..."
(cd "$ROOT/webhemi-ui" && npm install)

echo "[setup] composer install (webhemi-php)..."
(cd "$ROOT/webhemi-php" && composer install)

echo "[setup] importmap:install..."
(cd "$ROOT/webhemi-php" && php bin/console importmap:install)

echo "[setup] database create / migrate / seed..."
if ! (cd "$ROOT/webhemi-php" && php bin/console doctrine:database:create --if-not-exists); then
  echo "[setup] could not create the database. Is MariaDB/MySQL running?" >&2
  echo "        Default DATABASE_URL is in webhemi-php/.env (webhemi_dev)." >&2
  exit 1
fi
(cd "$ROOT/webhemi-php" && php bin/console doctrine:migrations:migrate -n)
(cd "$ROOT/webhemi-php" && php bin/console app:seed -n)

if [[ ! -f "$P12" ]]; then
  echo "[setup] trusting Symfony CA and generating *.${DOMAIN} certificate..."
  bash "$ROOT/scripts/dev/generate-cert.sh"
else
  echo "[setup] certificate already present: $P12"
  echo "[setup] ensuring Symfony local CA is trusted..."
  bash "$ROOT/scripts/dev/generate-cert.sh" --ca-only
fi

echo
echo "Setup complete. Next: make up"
echo "  Login:  https://127.0.0.1:8000/admin/login"
echo "  Admin:  admin@webhemi.local / admin"
echo
echo "Optional once per machine:"
echo "  hosts entries for ${DOMAIN}   # see docs/local-dev.md"
