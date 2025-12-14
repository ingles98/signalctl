#!/bin/bash
set -euo pipefail

SERVICE="signalctl"
BASE="/usr/local/lib/signalctl"
CONF="/etc/signalctl"
BIN="/usr/local/bin/signalctl-run"

usage() {
  echo "Usage:"
  echo "  $0 install <github_user> <repo> <github_token>"
  echo "  $0 uninstall"
  exit 1
}

[[ $EUID -eq 0 ]] || { echo "Run as root"; exit 1; }

install() {
  [[ $# -eq 4 ]] || usage

  local USER="$2"
  local REPO="$3"
  local TOKEN="$4"

  apt update
  apt install -y curl jq

  mkdir -p "$BASE/hooks" "$CONF"
  chmod 700 "$CONF"

  echo "$TOKEN" > "$CONF/github.token"
  chmod 600 "$CONF/github.token"

  echo "https://api.github.com/repos/$USER/$REPO/contents/signals.json" > "$CONF/raw_url"

  # Fetch script
  cat > "$BASE/fetch.sh" <<'EOF'
#!/bin/bash
set -euo pipefail

CONF="/etc/signalctl"
TOKEN=$(<"$CONF/github.token")
URL=$(<"$CONF/raw_url")

JSON=$(curl -fsS \
  -H "Authorization: Bearer $TOKEN" \
  -H "Accept: application/vnd.github+json" \
  "$URL")

echo "$JSON" | jq -r '.content' | base64 -d
EOF
  chmod 700 "$BASE/fetch.sh"

  # Apply script with logging
  cat > "$BASE/apply.sh" <<'EOF'
#!/bin/bash
set -euo pipefail

BASE="/usr/local/lib/signalctl"
CONF="/etc/signalctl"
STATE="$CONF/state.json"
TMP=$(mktemp)
LOG_TAG="signalctl"

log() {
    echo "[$(date +'%F %T')] $1"
    logger -t "$LOG_TAG" "$1"
}

JSON=$("$BASE/fetch.sh") || { log "Failed to fetch JSON"; exit 0; }

# Validate schema
echo "$JSON" | jq -e '
  .version == 1 and
  (.signals | type == "object")
' > /dev/null || { log "Invalid JSON schema"; exit 0; }

echo "$JSON" | jq '.signals' > "$TMP"

# Initialize state file
[[ -f "$STATE" ]] || echo "{}" > "$STATE"

jq -r '
  to_entries[] |
  "\(.key) \(.value)"
' "$TMP" | while read -r signal new; do
  old=$(jq -r --arg s "$signal" '.[$s] // empty' "$STATE")

  if [[ "$new" == "$old" ]]; then
    continue
  fi

  log "Signal '$signal' changed: '$old' → '$new'"

  export SIGNAL="$signal"
  export OLD_STATE="$old"
  export NEW_STATE="$new"

  HOOK="$BASE/hooks/$signal/$new.sh"
  if [[ -x "$HOOK" ]]; then
      log "Executing hook: $HOOK"
      "$HOOK"
      log "Hook '$signal/$new' executed successfully"
  else
      log "No hook implemented for signal '$signal' with state '$new'"
  fi
done

mv "$TMP" "$STATE"
log "State updated"
EOF
  chmod 700 "$BASE/apply.sh"

  # Runner
  cat > "$BIN" <<EOF
#!/bin/bash
exec $BASE/apply.sh
EOF
  chmod 700 "$BIN"

  # systemd service
  cat > /etc/systemd/system/$SERVICE.service <<EOF
[Unit]
Description=GitHub-based signaling service
After=network-online.target
Wants=network-online.target

[Service]
Type=oneshot
ExecStart=$BIN
EOF

  # systemd timer
  cat > /etc/systemd/system/$SERVICE.timer <<EOF
[Timer]
OnBootSec=30
OnUnitActiveSec=15
AccuracySec=5

[Install]
WantedBy=timers.target
EOF

  systemctl daemon-reload
  systemctl enable --now $SERVICE.timer

  echo "signalctl installed."
}

uninstall() {
  local KEEP_HOOKS=0

  # Check for optional flag
  if [[ "${2:-}" == "--keep-hooks" ]]; then
    KEEP_HOOKS=1
    echo "Current hooks will not be deleted."
  fi

  systemctl disable --now $SERVICE.timer 2>/dev/null || true
  rm -f /etc/systemd/system/$SERVICE.service /etc/systemd/system/$SERVICE.timer
  rm -f "$BIN"
  rm -rf "$CONF"
  if [[ $KEEP_HOOKS -eq 0 ]]; then
    rm -rf "$BASE"
  else
    # Keep hooks, remove everything else under BASE
    find "$BASE" -mindepth 1 -maxdepth 1 ! -name "hooks" -exec rm -rf {} +
  fi
  systemctl daemon-reload
  echo "signalctl removed."
}

case "${1:-}" in
  install) install "$@" ;;
  uninstall) uninstall ;;
  *) usage ;;
esac
