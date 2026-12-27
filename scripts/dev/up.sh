#!/usr/bin/env bash
# Start Storybook, UI build-watch+sync, and Symfony local server (HTTPS + p12).
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
PID_DIR="$ROOT/.dev/pids"
LOG_DIR="$ROOT/.dev/logs"
DOMAIN="${DOMAIN:-webhemi.local}"
P12="$ROOT/webhemi-php/var/certs/${DOMAIN}.p12"
mkdir -p "$PID_DIR" "$LOG_DIR"

fail_with_log() {
  local label="$1"
  local log_file="$2"
  echo "[$label] failed — see $log_file" >&2
  if [[ -f "$log_file" ]]; then
    echo "----- last lines of $log_file -----" >&2
    tail -n 40 "$log_file" >&2 || true
    echo "----- end of log -----" >&2
  fi
  exit 1
}

if [[ ! -x "$ROOT/webhemi-ui/node_modules/.bin/tsup" ]]; then
  echo "[ui] missing webhemi-ui dependencies (tsup not found)." >&2
  echo "     Run: make setup" >&2
  exit 1
fi

if [[ ! -f "$ROOT/webhemi-php/vendor/autoload.php" ]]; then
  echo "[php] missing Composer packages in webhemi-php." >&2
  echo "     Run: make setup" >&2
  exit 1
fi

is_running() {
  local pid_file="$1"
  [[ -f "$pid_file" ]] || return 1
  local pid
  pid="$(cat "$pid_file")"
  kill -0 "$pid" 2>/dev/null
}

start_bg() {
  local name="$1"
  shift
  local pid_file="$PID_DIR/${name}.pid"
  local log_file="$LOG_DIR/${name}.log"

  if is_running "$pid_file"; then
    echo "[$name] already running (pid $(cat "$pid_file"))"
    return 0
  fi

  echo "[$name] starting..."
  # New session so Storybook/watch survive script exit and later failures.
  (
    cd "$ROOT"
    if command -v setsid >/dev/null 2>&1; then
      exec setsid "$@"
    else
      exec perl -MPOSIX -e 'POSIX::setsid() or die "setsid: $!"; exec {$ARGV[0]} @ARGV or die "exec: $!"' -- "$@"
    fi
  ) </dev/null >"$log_file" 2>&1 &
  local pid=$!
  echo "$pid" >"$pid_file"
  echo "[$name] pid $pid — log: $log_file"
}

# Initial UI build + sync (all TSX lives in webhemi-ui; PHP stays zero-Node)
echo "[ui-sync] initial build..."
if ! (
  cd "$ROOT/webhemi-ui"
  npm run build
  cd "$ROOT/webhemi-php"
  bash bin/sync-ui.sh
) >"$LOG_DIR/ui-sync-initial.log" 2>&1; then
  fail_with_log "ui-sync" "$LOG_DIR/ui-sync-initial.log"
fi
echo "[ui-sync] done — see $LOG_DIR/ui-sync-initial.log"

# Storybook (UI design system)
start_bg storybook \
  bash -c "cd webhemi-ui && npm run storybook -- --host 127.0.0.1 --port 6006 --no-open"

# Watch UI sources → rebuild → sync into webhemi-php AssetMapper
start_bg ui-watch \
  bash -c '
    npx --yes chokidar-cli \
      "webhemi-ui/src/**/*" \
      "webhemi-ui/package.json" \
      -c "cd webhemi-ui && npm run build && cd ../webhemi-php && bash bin/sync-ui.sh" \
      --initial=false \
      --debounce 400
  '

# Trust the Symfony CA and ensure the wildcard cert exists (*.webhemi.local)
if [[ ! -f "$P12" ]]; then
  echo "[cert] missing $P12 — generating..."
  bash "$ROOT/scripts/dev/generate-cert.sh"
else
  bash "$ROOT/scripts/dev/generate-cert.sh" --ca-only
fi

if command -v symfony >/dev/null 2>&1; then
  echo "[symfony] starting daemon with p12 (${DOMAIN})..."
  symfony server:stop --dir="$ROOT/webhemi-php" >/dev/null 2>&1 || true
  if ! symfony serve -d \
    --dir="$ROOT/webhemi-php" \
    --port=8000 \
    --p12="$P12"; then
    echo "[symfony] serve failed. Check: symfony server:log --dir=$ROOT/webhemi-php" >&2
    exit 1
  fi
  echo "[symfony] https://127.0.0.1:8000/admin/login"
  echo "[symfony] https://admin.${DOMAIN}:8000/login"
  echo "[symfony] https://www.${DOMAIN}:8000/  (site Hello world)"
  echo "[symfony] https://www.${DOMAIN}:8000/api/site"
else
  echo "[symfony] CLI not found; falling back to php -S (HTTP only, no p12)"
  start_bg php-server \
    bash -c "cd webhemi-php && php -S 127.0.0.1:8000 -t public"
fi

echo
echo "Dev stack is up."
echo "  Storybook:  http://127.0.0.1:6006"
echo "  PHP admin:  https://127.0.0.1:8000/admin/login"
echo "  Admin host: https://admin.${DOMAIN}:8000/login  (needs hosts entry — see docs/local-dev.md)"
echo "  Site home:  https://www.${DOMAIN}:8000/"
echo "  Site API:   https://www.${DOMAIN}:8000/api/site"
echo "  Logs:       $LOG_DIR"
echo "  Stop with:  make down"
