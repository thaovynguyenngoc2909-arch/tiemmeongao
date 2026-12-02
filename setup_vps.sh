#!/usr/bin/env bash
set -Eeuo pipefail

readonly REPO_URL="https://github.com/thaovynguyenngoc2909-arch/tiemmeongao.git"
readonly APP_DIR="/opt/goclaw"
readonly DOMAIN="tiemmeongao.banthapcam.com"
readonly SSH_PORT="2018"

die() {
  printf 'ERROR: %s\n' "$*" >&2
  exit 1
}

if [[ "${EUID}" -ne 0 ]]; then
  die "Run this script as root."
fi

if [[ "$#" -eq 2 ]]; then
  GEMINI_API_KEY="$1"
  TELEGRAM_BOT_TOKEN="$2"
elif [[ "$#" -eq 0 ]]; then
  read -r -s -p "Gemini API key: " GEMINI_API_KEY
  printf '\n'
  read -r -s -p "Telegram bot token: " TELEGRAM_BOT_TOKEN
  printf '\n'
else
  die "Usage: bash setup_vps.sh [GEMINI_API_KEY TELEGRAM_BOT_TOKEN]"
fi

[[ -n "$GEMINI_API_KEY" ]] || die "Gemini API key is required."
[[ -n "$TELEGRAM_BOT_TOKEN" ]] || die "Telegram bot token is required."
[[ "$GEMINI_API_KEY$TELEGRAM_BOT_TOKEN" != *$'\n'* ]] || die "Secret values must not contain newlines."
[[ "$GEMINI_API_KEY$TELEGRAM_BOT_TOKEN" != *$'\r'* ]] || die "Secret values must not contain carriage returns."

if [[ ! -r /etc/os-release ]]; then
  die "Cannot identify the operating system."
fi
# shellcheck disable=SC1091
source /etc/os-release
[[ "${ID:-}" == "ubuntu" && "${VERSION_ID:-}" == "24.04" ]] || die "This script requires Ubuntu 24.04."

export DEBIAN_FRONTEND=noninteractive
apt-get update
apt-get install -y ca-certificates curl git gnupg make openssl python3 ufw

if ! GIT_TERMINAL_PROMPT=0 git ls-remote --exit-code "$REPO_URL" refs/heads/main >/dev/null 2>&1; then
  die "Cannot anonymously read the main branch. Make the GitHub repository public, then retry."
fi

install -m 0755 -d /etc/apt/keyrings
curl -fsSL https://download.docker.com/linux/ubuntu/gpg -o /etc/apt/keyrings/docker.asc
chmod a+r /etc/apt/keyrings/docker.asc
docker_codename="${UBUNTU_CODENAME:-$VERSION_CODENAME}"
printf 'deb [arch=%s signed-by=/etc/apt/keyrings/docker.asc] https://download.docker.com/linux/ubuntu %s stable\n' \
  "$(dpkg --print-architecture)" "$docker_codename" > /etc/apt/sources.list.d/docker.list

curl -1fsSL https://dl.cloudsmith.io/public/caddy/stable/gpg.key \
  | gpg --dearmor --yes -o /usr/share/keyrings/caddy-stable-archive-keyring.gpg
curl -1fsSL https://dl.cloudsmith.io/public/caddy/stable/debian.deb.txt \
  -o /etc/apt/sources.list.d/caddy-stable.list
chmod o+r /usr/share/keyrings/caddy-stable-archive-keyring.gpg /etc/apt/sources.list.d/caddy-stable.list

apt-get update
apt-get install -y docker-ce docker-ce-cli containerd.io docker-buildx-plugin docker-compose-plugin caddy
systemctl enable --now docker

ufw allow "${SSH_PORT}/tcp"
ufw allow 80/tcp
ufw allow 443/tcp
ufw --force enable

if [[ -e "$APP_DIR" ]]; then
  [[ -d "$APP_DIR/.git" ]] || die "$APP_DIR already exists and is not a Git repository; move it aside before retrying."
  current_origin="$(git -C "$APP_DIR" remote get-url origin 2>/dev/null || true)"
  [[ "$current_origin" == "$REPO_URL" ]] || die "$APP_DIR has a different origin; preserve or reconcile it manually before retrying."
  git -C "$APP_DIR" fetch origin main
  git -C "$APP_DIR" switch main
  git -C "$APP_DIR" pull --ff-only origin main
else
  git clone --branch main --single-branch "$REPO_URL" "$APP_DIR"
fi

cd "$APP_DIR"
umask 077
if [[ ! -f .env ]]; then
  install -m 0600 /dev/null .env
fi
chmod 0600 .env

get_env_value() {
  local key="$1"
  local line
  line="$(grep -m1 "^${key}=" .env || true)"
  printf '%s' "${line#*=}"
}

set_env_value() {
  local key="$1"
  local value="$2"
  local temporary
  temporary="$(mktemp "${APP_DIR}/.env.XXXXXX")"
  awk -v prefix="${key}=" 'index($0, prefix) != 1' .env > "$temporary"
  printf '%s=%s\n' "$key" "$value" >> "$temporary"
  chmod 0600 "$temporary"
  mv -f "$temporary" .env
}

gateway_token="$(get_env_value GOCLAW_GATEWAY_TOKEN)"
[[ -n "$gateway_token" ]] || gateway_token="$(openssl rand -hex 32)"
encryption_key="$(get_env_value GOCLAW_ENCRYPTION_KEY)"
[[ -n "$encryption_key" ]] || encryption_key="$(openssl rand -hex 32)"
postgres_password="$(get_env_value POSTGRES_PASSWORD)"
[[ -n "$postgres_password" ]] || postgres_password="$(openssl rand -hex 32)"

set_env_value GOCLAW_GATEWAY_TOKEN "$gateway_token"
set_env_value GOCLAW_ENCRYPTION_KEY "$encryption_key"
set_env_value POSTGRES_PASSWORD "$postgres_password"
set_env_value GOCLAW_GEMINI_API_KEY "$GEMINI_API_KEY"
set_env_value TELEGRAM_BOT_TOKEN "$TELEGRAM_BOT_TOKEN"
set_env_value GOCLAW_PORT "127.0.0.1:18790"
set_env_value POSTGRES_PORT "127.0.0.1:5432"
chmod 0600 .env

TELEGRAM_BOT_TOKEN="$TELEGRAM_BOT_TOKEN" python3 - <<'PY'
import json
import os
import urllib.parse
import urllib.request

token = os.environ["TELEGRAM_BOT_TOKEN"]

def call(method, values=None):
    body = urllib.parse.urlencode(values or {}).encode()
    request = urllib.request.Request(
        f"https://api.telegram.org/bot{token}/{method}",
        data=body,
        method="POST",
    )
    try:
        with urllib.request.urlopen(request, timeout=20) as response:
            result = json.load(response)
    except Exception as exc:
        raise SystemExit(f"Telegram {method} request failed ({type(exc).__name__}).") from None
    if not result.get("ok"):
        raise SystemExit(f"Telegram {method} request was rejected.")
    return result["result"]

bot = call("getMe")
if bot.get("username") != "ngaomini_bot":
    raise SystemExit("The supplied token does not belong to @ngaomini_bot.")
call("deleteWebhook", {"drop_pending_updates": "false"})
print("Telegram identity verified and old webhook removed.")
PY

install -o root -g root -m 0644 Caddyfile /etc/caddy/Caddyfile
caddy validate --config /etc/caddy/Caddyfile --adapter caddyfile
systemctl enable --now caddy

make up-build
systemctl reload caddy

healthy=0
for _ in {1..30}; do
  if curl --fail --silent http://127.0.0.1:18790/health >/dev/null; then
    healthy=1
    break
  fi
  sleep 2
done
[[ "$healthy" -eq 1 ]] || die "GoClaw did not become healthy; inspect Docker Compose logs."

printf '\nDeployment complete.\n'
printf 'Dashboard: https://%s\n' "$DOMAIN"
printf 'GOCLAW_GATEWAY_TOKEN: %s\n' "$gateway_token"
printf 'Keep this token private.\n'
