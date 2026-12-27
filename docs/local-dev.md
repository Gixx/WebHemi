# Local development (hub)

## Quick start

From the hub root:

```bash
make         # help (default when no target is given)
make setup   # once: npm/composer, DB create+migrate+seed, HTTPS cert
make up      # Storybook + UI watch/sync + Symfony HTTPS
make status
make down
make cert    # trust Symfony CA + regenerate *.webhemi.local PKCS#12
make test php   # PHPUnit
make test ui    # typecheck, lint, Storybook Vitest, Chromatic
make test       # both
```

`make setup` is idempotent: it installs UI and PHP dependencies, runs `importmap:install`, creates `webhemi_dev` if needed, migrates, seeds, and generates the p12 when missing.

If `make up` fails, the last lines of the relevant log under `.dev/logs/` are printed (for example `ui-sync-initial.log`).

### Chromatic token (for `make test ui`)

Chromatic publishes from your machine; set the project token once:

```bash
# hub root .env (gitignored)
echo 'CHROMATIC_PROJECT_TOKEN=chpt_…' >> .env
```

Copy the token from Chromatic → project → Manage → Configure. Same secret as GitHub Actions `CHROMATIC_PROJECT_TOKEN`.

| URL | What you get |
|-----|----------------|
| http://127.0.0.1:6006 | Storybook (`webhemi-ui`) |
| https://127.0.0.1:8000/admin/login | Admin login (path mode / IP) |
| https://admin.webhemi.local:8000/login | Admin login (domain mode; rewritten to `/admin/login`) |
| https://www.webhemi.local:8000/login | Frontend (site) login stub |
| https://www.webhemi.local:8000/ | Public site home (shipped `default` theme Hello world) |
| https://www.webhemi.local:8000/api/site | Thin public site API (Host → Site + theme) |

Logs and PIDs live under `.dev/` (gitignored).
Certificate files live under `webhemi-php/var/certs/` (gitignored via `var/`).

## HTTPS certificate (`*.webhemi.local`)

`make cert` trusts the Symfony local CA (`symfony server:ca:install`, may ask for your password) and writes the wildcard p12:

```bash
make cert
# → webhemi-php/var/certs/webhemi.local.p12
```

SAN includes: `webhemi.local`, `*.webhemi.local`, `localhost`, `127.0.0.1`.

`make setup` and `make up` also trust the CA. Restart the browser after the first successful trust.

Then `make up` starts:

```bash
symfony serve -d --dir=webhemi-php --p12=webhemi-php/var/certs/webhemi.local.p12
```

If the p12 is missing, `make up` generates it automatically. Chrome uses the macOS trust store after `make cert`.

## Why `/` is JSON

`/` is the **site** home (theme-aware Hello world). Use **`/admin`** or **`/admin/login`** for the control panel (or `admin.webhemi.local` in domain mode).

## Hosts file (`admin.webhemi.local`)

### Windows browser → edit Windows hosts

`C:\Windows\System32\drivers\etc\hosts`

```text
127.0.0.1   webhemi.local
127.0.0.1   admin.webhemi.local
127.0.0.1   www.webhemi.local
```

### curl / tools inside WSL → edit WSL `/etc/hosts`

```bash
sudo tee -a /etc/hosts <<'EOF'
127.0.0.1   webhemi.local
127.0.0.1   admin.webhemi.local
127.0.0.1   www.webhemi.local
EOF
```

## React UI (zero-Node in webhemi-php)

All TypeScript/React (including admin pages) lives in **`webhemi-ui`**.

`webhemi-php` only has tiny plain JS controllers that re-export from `@webhemi/ui`:

```js
import { LoginPage } from '@webhemi/ui';
export default LoginPage;
```

No `package.json` / `node_modules` in `webhemi-php`. After UI changes:

```bash
make sync-ui
# or: (cd webhemi-ui && npm run build) && (cd webhemi-php && bash bin/sync-ui.sh)
```

`make up` runs Storybook + UI watch→sync + Symfony; Node runs only for `webhemi-ui`.

## Makefile vs DDEV

| | Makefile (now) | DDEV (later) |
|--|----------------|--------------|
| Storybook + UI watch | Native Node processes | Extra service / sidecar |
| Symfony | `symfony serve` + local p12 | nginx + PHP-FPM container |
| Custom hostnames | Manual hosts file | Built-in `*.ddev.site` |
| DB | MariaDB `webhemi_dev` (default) | MySQL/Postgres easy |

**Use Make now** for UI↔PHP sync ergonomics. Consider DDEV later for containerized PHP/DB.

## Browser testing (Playwright MCP)

The hub ships [`.cursor/mcp.json`](../.cursor/mcp.json) with the Playwright MCP server. Cursor Agent can then open Chrome, click through Storybook and the admin UI, and read console/network output.

- Uses installed Google Chrome (`--browser=chrome`)
- After clone or config change: `cursor-agent mcp enable playwright` (or approve the server in Cursor)

## Prerequisites

- PHP ≥ 8.4, Composer, Symfony CLI (`symfony`), OpenSSL
- Node/npm (Storybook + UI build)
- Google Chrome (Playwright MCP browser tests)
- MariaDB/MySQL for `webhemi_dev` (see `webhemi-php/.env`)
- `make setup` once after clone (trusts the Symfony CA; macOS may ask for your password)
