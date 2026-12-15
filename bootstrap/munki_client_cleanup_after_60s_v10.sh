#!/bin/bash
# Munki one-time cleanup v10 SAFE LOG VERSION
# Fix:
# - prevents huge log growth
# - no verbose launchctl print output
# - stops Munki + removes config/tools/temp
# - disables SSH / Remote Login
# - caps log size

set -u

DELAY_SECONDS="${1:-60}"
LOG_FILE="/var/log/munki-one-time-cleanup.log"
MAX_LOG_SIZE_BYTES=1048576   # 1 MB
REMOTE_TMP="/tmp/munki-deploy"
SELF_PATH="$0"

safe_log_reset_if_large() {
  if [[ -f "$LOG_FILE" ]]; then
    local size
    size="$(/usr/bin/stat -f%z "$LOG_FILE" 2>/dev/null || echo 0)"
    if [[ "$size" -gt "$MAX_LOG_SIZE_BYTES" ]]; then
      /bin/mv "$LOG_FILE" "${LOG_FILE}.old" 2>/dev/null || true
      : > "$LOG_FILE"
    fi
  fi
}

log() {
  safe_log_reset_if_large
  echo "$(date '+%Y-%m-%d %H:%M:%S')  $1" >> "$LOG_FILE"
}

run_quiet() {
  local desc="$1"
  shift
  log "RUN: $desc"
  "$@" >/dev/null 2>&1
  local rc=$?
  log "EXIT($rc): $desc"
  return $rc
}

sleep "$DELAY_SECONDS"

: > "$LOG_FILE"
log "===== Mulai cleanup one-time deployment v10 ====="

log "Stop proses Munki"
/usr/bin/pkill -f managedsoftwareupdate >/dev/null 2>&1 || true
/usr/bin/pkill -f ManagedSoftwareUpdate >/dev/null 2>&1 || true
/usr/bin/pkill -f "Managed Software Center" >/dev/null 2>&1 || true

log "Unload Munki LaunchDaemons/LaunchAgents"
for plist in /Library/LaunchDaemons/com.googlecode.munki.*.plist /Library/LaunchAgents/com.googlecode.munki.*.plist; do
  [[ -e "$plist" ]] || continue
  /bin/launchctl bootout system "$plist" >/dev/null 2>&1 || true
  /bin/launchctl unload "$plist" >/dev/null 2>&1 || true
done

if [[ -x /usr/local/munki/uninstall_munki.sh ]]; then
  log "Menjalankan uninstall_munki.sh"
  /usr/local/munki/uninstall_munki.sh >/dev/null 2>&1 || true
fi

log "Menghapus Munki app/tools/config/cache/temp"
/bin/rm -rf \
  "/Applications/Managed Software Center.app" \
  "/Applications/Managed Software Update.app" \
  "/usr/local/munki" \
  "/Library/Managed Installs" \
  "/Library/Preferences/ManagedInstalls.plist" \
  "/Library/Preferences/ManagedInstalls" \
  /Library/LaunchDaemons/com.googlecode.munki.*.plist \
  /Library/LaunchAgents/com.googlecode.munki.*.plist \
  "/Library/Logs/Munki" \
  "/var/log/munki-client-setup.log" \
  "$REMOTE_TMP" >/dev/null 2>&1 || true

log "Forget pkg receipts Munki"
for pkgid in $(/usr/sbin/pkgutil --pkgs 2>/dev/null | /usr/bin/grep -Ei 'munki|munkitools|googlecode' || true); do
  /usr/sbin/pkgutil --forget "$pkgid" >/dev/null 2>&1 || true
done

log "Disable Remote Login / SSH"

# Method paling stabil
/usr/bin/sudo /bin/launchctl unload -w /System/Library/LaunchDaemons/ssh.plist >/dev/null 2>&1 || true

# Kill process kalau masih ada
/usr/bin/pkill -x sshd >/dev/null 2>&1 || true

sleep 2

# Verifikasi
if /usr/bin/pgrep -x sshd >/dev/null 2>&1; then
  log "WARNING: sshd masih berjalan"
else
  log "OK: sshd sudah berhenti"
fi

sleep 2

REMOTE_STATUS="$(/usr/sbin/systemsetup -getremotelogin 2>/dev/null || true)"
log "Remote Login status: $REMOTE_STATUS"

log "Cleanup selesai."
/bin/rm -f "$SELF_PATH" >/dev/null 2>&1 || true
exit 0
