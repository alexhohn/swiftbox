#!/bin/sh
# Disposable Homebox server for SwiftBox live tests, on http://localhost:7799.
# Builds the backend from a local clone of sysadminsmedia/homebox and keeps
# the SQLite database, uploads and log in $HOMEBOX_REPO/.tmp-testserver
# (git-excluded). Never point the app's tests at a real server.
#
#   HOMEBOX_REPO=~/Documents/Code/homebox scripts/test-server.sh
#   tail -f ~/Documents/Code/homebox/.tmp-testserver/server.log
#   kill "$(cat ~/Documents/Code/homebox/.tmp-testserver/server.pid)"
set -eu
REPO="${HOMEBOX_REPO:-$HOME/Documents/Code/homebox}"
RUN="$REPO/.tmp-testserver"
mkdir -p "$RUN/data" "$REPO/backend/app/api/static/public"
# The backend embeds the web UI; a placeholder page is enough for the API.
[ -n "$(ls "$REPO/backend/app/api/static/public")" ] ||
  echo '<html><body>test server</body></html>' > "$REPO/backend/app/api/static/public/index.html"
(cd "$REPO/backend" && go build -o "$RUN/homebox" ./app/api)
cd "$RUN"
# Throwaway secret, generated once and kept next to the test data.
[ -s pepper ] || openssl rand -base64 48 > pepper
HBOX_AUTH_API_KEY_PEPPER="$(cat pepper)" \
HBOX_WEB_PORT=7799 \
HBOX_STORAGE_CONN_STRING="file://$RUN/data" \
HBOX_DATABASE_SQLITE_PATH="$RUN/data/homebox.db?_pragma=busy_timeout=999&_pragma=journal_mode=WAL&_fk=1&_time_format=sqlite" \
HBOX_OPTIONS_ALLOW_ANALYTICS=false \
HBOX_OPTIONS_CHECK_GITHUB_RELEASE=false \
HBOX_LOG_LEVEL=warn \
nohup ./homebox > server.log 2>&1 &
echo $! > server.pid
echo "Homebox test server pid $(cat server.pid), log $RUN/server.log"
