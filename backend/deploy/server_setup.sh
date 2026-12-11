#!/usr/bin/env bash
# Sets up and starts the SiteLog backend on a fresh Ubuntu/Debian server, reached by its IP.
#
#   sudo bash deploy/server_setup.sh <server-ip> [port]
#
# Safe to run again after uploading new code: it keeps the existing .env.docker
# (secrets, database password) and only rebuilds and restarts the containers.
set -euo pipefail

IP="${1:-}"
PORT="${2:-80}"
cd "$(dirname "$0")/.."   # the backend folder

if [ -z "$IP" ]; then
  echo "Usage: sudo bash deploy/server_setup.sh <server-ip> [port]" >&2
  exit 1
fi
if [ "$(id -u)" -ne 0 ]; then
  echo "Run with sudo." >&2
  exit 1
fi

# 1. Docker
if ! command -v docker >/dev/null 2>&1 || ! docker compose version >/dev/null 2>&1; then
  echo "== Installing Docker"
  apt-get update -qq
  apt-get install -y -qq ca-certificates curl
  curl -fsSL https://get.docker.com | sh
fi
systemctl enable --now docker >/dev/null 2>&1 || true

# 2. Settings (created once, with fresh random secrets)
ORIGIN="http://$IP"
[ "$PORT" != "80" ] && ORIGIN="http://$IP:$PORT"
if [ ! -f .env.docker ]; then
  echo "== Writing .env.docker"
  rand() { head -c 48 /dev/urandom | base64 | tr -dc 'A-Za-z0-9' | head -c "$1"; }
  DBPW="$(rand 32)"
  SECRET="$(rand 60)"
  sed -e "s|change-me-db-password|$DBPW|g" \
      -e "s|change-me-to-a-long-random-string|$SECRET|" \
      -e "s|^DJANGO_ALLOWED_HOSTS=.*|DJANGO_ALLOWED_HOSTS=$IP|" \
      -e "s|^DJANGO_CSRF_TRUSTED_ORIGINS=.*|DJANGO_CSRF_TRUSTED_ORIGINS=$ORIGIN|" \
      .env.docker.example > .env.docker
  chmod 600 .env.docker
else
  echo "== Keeping existing .env.docker"
fi
# Port for docker compose (read from .env; not used inside the containers).
echo "WEB_PORT=$PORT" > .env

# 3. Firewall: open the web port if ufw is on. The database port is never published.
if command -v ufw >/dev/null 2>&1 && ufw status | grep -q "Status: active"; then
  ufw allow "$PORT/tcp" >/dev/null
  echo "== ufw: opened port $PORT"
fi

# 4. Build and start
echo "== Building and starting (first build takes a few minutes)"
docker compose up -d --build

echo "== Waiting for the API"
for _ in $(seq 1 60); do
  if curl -fsS "http://127.0.0.1:$PORT/api/health/" >/dev/null 2>&1; then
    echo
    echo "SiteLog is running at $ORIGIN"
    echo "  Admin panel:     $ORIGIN/admin/"
    echo "  App server URL:  $ORIGIN"
    echo
    echo "Create your admin login (first time only):"
    echo "  sudo docker compose exec api python manage.py createsuperuser"
    exit 0
  fi
  sleep 3
done
echo "The API did not come up. Check: sudo docker compose logs api" >&2
exit 1
