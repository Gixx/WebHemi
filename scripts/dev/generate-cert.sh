#!/usr/bin/env bash
# Generate a wildcard PKCS#12 cert for *.webhemi.local signed by Symfony CLI CA.
set -euo pipefail

DOMAIN="${DOMAIN:-webhemi.local}"
PHP_ROOT="$(cd "$(dirname "$0")/../../webhemi-php" && pwd)"
CERT_DIR="$PHP_ROOT/var/certs"

# Symfony CLI v5.17+ uses the OS config dir; older installs keep ~/.symfony5.
# Linux: ~/.config/symfony-cli  macOS: ~/Library/Application Support/symfony-cli
ca_candidates() {
  local xdg="${XDG_CONFIG_HOME:-$HOME/.config}"
  printf '%s\n' \
    "$HOME/.symfony5/certs" \
    "$xdg/symfony-cli/certs" \
    "$HOME/.config/symfony-cli/certs" \
    "$HOME/Library/Application Support/symfony-cli/certs"
}

resolve_ca_dir() {
  local dir
  while IFS= read -r dir; do
    if [[ -f "$dir/rootCA.pem" && -f "$dir/rootCA-key.pem" ]]; then
      printf '%s\n' "$dir"
      return 0
    fi
  done < <(ca_candidates)
  return 1
}

CA_DIR="$(resolve_ca_dir || true)"
if [[ -z "$CA_DIR" ]]; then
  echo "Symfony local CA not found. Installing..."
  if ! symfony server:ca:install; then
    # ca:install writes the PEM files even when trust-store registration needs sudo.
    CA_DIR="$(resolve_ca_dir || true)"
    if [[ -z "$CA_DIR" ]]; then
      echo "Could not create the Symfony local CA." >&2
      echo "Run this in a terminal (it may ask for your password):" >&2
      echo "  symfony server:ca:install" >&2
      exit 1
    fi
    echo "CA files created, but the OS trust-store install failed."
    echo "HTTPS will work; browsers may warn until you run: symfony server:ca:install"
  else
    CA_DIR="$(resolve_ca_dir || true)"
    if [[ -z "$CA_DIR" ]]; then
      echo "symfony server:ca:install finished, but rootCA.pem was not found." >&2
      echo "Looked in:" >&2
      ca_candidates >&2
      exit 1
    fi
  fi
fi

echo "Using Symfony CA: $CA_DIR"

mkdir -p "$CERT_DIR"

echo "Generating key + CSR for ${DOMAIN} / *.${DOMAIN} ..."
openssl req -new -nodes -newkey rsa:2048 \
  -keyout "${CERT_DIR}/${DOMAIN}.key" \
  -out "${CERT_DIR}/${DOMAIN}.csr" \
  -subj "/CN=${DOMAIN}" \
  -addext "subjectAltName=DNS:${DOMAIN},DNS:*.${DOMAIN},DNS:localhost,IP:127.0.0.1"

echo "Signing with Symfony root CA..."
openssl x509 -req \
  -in "${CERT_DIR}/${DOMAIN}.csr" \
  -CA "$CA_DIR/rootCA.pem" \
  -CAkey "$CA_DIR/rootCA-key.pem" \
  -CAcreateserial \
  -out "${CERT_DIR}/${DOMAIN}.crt" \
  -days 825 \
  -sha256 \
  -copy_extensions copy

echo "Exporting PKCS#12 (empty password)..."
openssl pkcs12 -export \
  -out "${CERT_DIR}/${DOMAIN}.p12" \
  -inkey "${CERT_DIR}/${DOMAIN}.key" \
  -in "${CERT_DIR}/${DOMAIN}.crt" \
  -passout pass:

chmod 600 "${CERT_DIR}/${DOMAIN}.key" "${CERT_DIR}/${DOMAIN}.p12" 2>/dev/null || true

echo
echo "Created: ${CERT_DIR}/${DOMAIN}.p12"
echo "SAN check:"
openssl x509 -in "${CERT_DIR}/${DOMAIN}.crt" -noout -ext subjectAltName
echo
echo "Start with: make up"
echo "Or: symfony serve -d --dir=webhemi-php --p12=webhemi-php/var/certs/${DOMAIN}.p12"
