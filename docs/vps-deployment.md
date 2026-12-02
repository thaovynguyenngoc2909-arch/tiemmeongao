# Ubuntu VPS deployment

The repository includes a Caddy reverse-proxy config and a GitHub Actions
workflow for deploying the `main` branch to `/opt/goclaw`.

## VPS prerequisites

Before the first workflow run, prepare an Ubuntu 24.04 server with:

- Docker Engine, the Docker Compose plugin, `make`, Python 3, OpenSSL, and Caddy.
- The repository cloned at `/opt/goclaw`, with `origin` pointing to your GitHub
  repository and the local `main` branch tracking `origin/main`.
- A deployment account that can access Docker and can non-interactively install
  the Caddyfile and validate/reload the Caddy service.
- The repository `.env` excluded from Git. The workflow initializes missing
  GoClaw, encryption, and PostgreSQL secrets and binds the app/database ports
  to loopback.

The workflow builds from source, runs the database upgrade, reloads Caddy, and
checks the local GoClaw health endpoint. It also removes any Telegram webhook
before the long-polling channel starts.

## GitHub Actions secrets

Add these under **Settings → Secrets and variables → Actions → New repository
secret**:

| Secret | Value |
|---|---|
| `DEPLOY_HOST` | VPS IP or hostname |
| `DEPLOY_PORT` | SSH port |
| `DEPLOY_USER` | SSH deployment account |
| `DEPLOY_SSH_KEY` | Private key for that account; install its public key on the VPS |
| `DEPLOY_KNOWN_HOSTS` | Verified SSH host-key line for the VPS and port |
| `GEMINI_API_KEY` | Gemini API key; written to the server as `GOCLAW_GEMINI_API_KEY` |
| `TELEGRAM_BOT_TOKEN` | Telegram bot token; enables GoClaw Telegram long polling |

Use a dedicated deployment key and verify the host-key fingerprint through a
trusted channel before adding `DEPLOY_KNOWN_HOSTS`. Never commit `.env` or paste
private keys/API tokens into workflow files or chat.

## First run and dashboard

Push to `main` or run **Actions → Deploy GoClaw → Run workflow**. The first
deployment generates `GOCLAW_GATEWAY_TOKEN`, `GOCLAW_ENCRYPTION_KEY`, and
`POSTGRES_PASSWORD` on the VPS and keeps them in `/opt/goclaw/.env`.

Dashboard: `https://tiemmeongao.banthapcam.com`

Retrieve the gateway token only in your own trusted SSH terminal:

```bash
sudo awk -F= '$1 == "GOCLAW_GATEWAY_TOKEN" { print $2 }' /opt/goclaw/.env
```

The workflow never prints this token. Telegram uses long polling; the
`TELEGRAM_BOT_TOKEN` environment variable is read directly by GoClaw and
automatically enables its Telegram channel.
