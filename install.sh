#!/usr/bin/env bash
# AutoSlice installer / updater for a Debian 13 LXC. Run as root; safe to run again.
set -euo pipefail

SRC="$(cd "$(dirname "$0")" && pwd)"
APP=/opt/autoslice
DATA=/var/lib/autoslice
ENVFILE=/etc/autoslice/env

[ "$(id -u)" -eq 0 ] || { echo "Run as root." >&2; exit 1; }
[ "$SRC" != "$APP" ] || { echo "Do not run from $APP." >&2; exit 1; }

echo "==> Packages"
apt-get update -qq
DEBIAN_FRONTEND=noninteractive apt-get install -y -qq python3 python3-venv nodejs npm curl openssl >/dev/null

id autoslice >/dev/null 2>&1 || useradd --system --home-dir "$DATA" --shell /usr/sbin/nologin autoslice
mkdir -p "$APP" "$DATA/uploads" /etc/autoslice

echo "==> Backend"
rm -rf "$APP/backend"
cp -r "$SRC/backend" "$APP/backend"
[ -x "$APP/venv/bin/python" ] || python3 -m venv "$APP/venv"
"$APP/venv/bin/pip" install -q -r "$APP/backend/requirements.txt"

echo "==> Frontend (takes a few minutes)"
rm -rf "$APP/build"
cp -r "$SRC/frontend" "$APP/build"
( cd "$APP/build"
  mkdir -p public
  npm ci --no-audit --no-fund --loglevel=error
  NEXT_TELEMETRY_DISABLED=1 BACKEND_URL=http://127.0.0.1:8000 npm run build )
rm -rf "$APP/frontend"
cp -r "$APP/build/.next/standalone" "$APP/frontend"
cp -r "$APP/build/.next/static" "$APP/frontend/.next/static"
cp -r "$APP/build/public" "$APP/frontend/public"
rm -rf "$APP/build"

FIRST=0
if [ ! -f "$ENVFILE" ]; then
  FIRST=1
  PASS="$(openssl rand -hex 12)"
  ( umask 077
    cat > "$ENVFILE" <<CONF
JWT_SECRET_KEY=$(openssl rand -hex 32)
DB_PATH=$DATA/autoslice.db
UPLOAD_DIR=$DATA/uploads
MAX_UPLOAD_SIZE_MB=200
JOB_RETENTION_HOURS=168
ADMIN_EMAIL=${ADMIN_EMAIL:-admin@example.com}
ADMIN_PASSWORD=$PASS
# Optional e-mail (verification and password reset):
#SMTP_HOST=smtp-relay.brevo.com
#SMTP_PORT=587
#SMTP_USER=
#SMTP_PASSWORD=
#FROM_EMAIL=
#APP_BASE_URL=https://autoslice.example.com
CONF
  )
fi

# Updating an older install: keep uploads for 7 days instead of the 24 hour default
grep -q '^JOB_RETENTION_HOURS=' "$ENVFILE" || echo 'JOB_RETENTION_HOURS=168' >> "$ENVFILE"

chown -R autoslice:autoslice "$DATA"
chmod 750 "$DATA"

echo "==> Services"
cat > /etc/systemd/system/autoslice-backend.service <<UNIT
[Unit]
Description=AutoSlice backend
After=network.target

[Service]
User=autoslice
WorkingDirectory=$APP/backend
EnvironmentFile=$ENVFILE
Environment=PYTHONUNBUFFERED=1 PYTHONDONTWRITEBYTECODE=1
ExecStart=$APP/venv/bin/uvicorn app.main:app --host 127.0.0.1 --port 8000
Restart=on-failure
NoNewPrivileges=yes

[Install]
WantedBy=multi-user.target
UNIT

cat > /etc/systemd/system/autoslice-frontend.service <<UNIT
[Unit]
Description=AutoSlice frontend
After=autoslice-backend.service

[Service]
User=autoslice
WorkingDirectory=$APP/frontend
Environment=NODE_ENV=production PORT=3000 HOSTNAME=0.0.0.0 NEXT_TELEMETRY_DISABLED=1 BACKEND_URL=http://127.0.0.1:8000
ExecStart=/usr/bin/node server.js
Restart=on-failure
NoNewPrivileges=yes

[Install]
WantedBy=multi-user.target
UNIT

# Remove uploaded jobs after 7 days (community uploads are kept)
cat > /etc/systemd/system/autoslice-cleanup.service <<UNIT
[Unit]
Description=Remove old AutoSlice uploads

[Service]
Type=oneshot
User=autoslice
ExecStart=/usr/bin/find $DATA/uploads -mindepth 1 -maxdepth 1 -type d ! -name community -mtime +7 -exec rm -rf {} +
UNIT

cat > /etc/systemd/system/autoslice-cleanup.timer <<UNIT
[Unit]
Description=Daily AutoSlice upload cleanup

[Timer]
OnCalendar=daily
Persistent=true

[Install]
WantedBy=timers.target
UNIT

systemctl daemon-reload
systemctl enable -q autoslice-backend autoslice-frontend autoslice-cleanup.timer
systemctl restart autoslice-backend autoslice-frontend
systemctl start autoslice-cleanup.timer

echo "==> Waiting for the app"
ok=0
for _ in $(seq 1 60); do
  if curl -fsS http://127.0.0.1:8000/health >/dev/null 2>&1 \
     && curl -fsS -o /dev/null http://127.0.0.1:3000/login 2>/dev/null; then ok=1; break; fi
  sleep 1
done
[ "$ok" -eq 1 ] || { echo "Not responding. Check: journalctl -u 'autoslice-*' -n 50" >&2; exit 1; }

IP="$(hostname -I 2>/dev/null | awk '{print $1}')"
echo
echo "AutoSlice runs at http://${IP:-<ip>}:3000"
if [ "$FIRST" -eq 1 ]; then
  # The account now exists in the database; do not keep its password on disk
  sed -i '/^ADMIN_PASSWORD=/d' "$ENVFILE"
  echo "Login:    admin"
  echo "Password: $PASS   (shown only once - change it under Settings)"
fi
