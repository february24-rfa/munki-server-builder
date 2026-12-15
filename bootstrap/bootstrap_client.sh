#!/bin/bash
# bootstrap_client.sh
# Client Pull Bootstrap for One-Time Munki Deployment
#
# Cara pakai di client:
#   curl -fsSL http://IP-SERVER/munki_bootstrap/bootstrap_client.sh -o /tmp/bootstrap_client.sh
#   chmod +x /tmp/bootstrap_client.sh
#   sudo SERVER_URL="http://IP-SERVER" CLIENT_ID="macOS-Office" /tmp/bootstrap_client.sh
#
# Atau one-liner:
#   curl -fsSL http://IP-SERVER/munki_bootstrap/bootstrap_client.sh | sudo SERVER_URL="http://IP-SERVER" CLIENT_ID="macOS-Office" bash

set -u

SERVER_URL="${SERVER_URL:-}"
MUNKI_REPO_URL="${MUNKI_REPO_URL:-$SERVER_URL/munki_repo}"
BOOTSTRAP_URL="${BOOTSTRAP_URL:-$SERVER_URL/munki_bootstrap}"

CLIENT_ID="${CLIENT_ID:-macOS-Office}"
UNATTENDED="${UNATTENDED:-true}"
CLEANUP_DELAY="${CLEANUP_DELAY:-60}"

WORK_DIR="/tmp/munki-bootstrap"
LOG_FILE="/var/log/munki-bootstrap-client.log"

MUNKI_PKG_NAME="munkitools-7.1.05683.pkg"
SETUP_SCRIPT_NAME="setup_munki_client_onetime_v8.sh"
CLEANUP_SCRIPT_NAME="munki_client_cleanup_after_60s_v10.sh"

MUNKI_PKG="$WORK_DIR/$MUNKI_PKG_NAME"
SETUP_SCRIPT="$WORK_DIR/$SETUP_SCRIPT_NAME"
CLEANUP_SCRIPT="$WORK_DIR/$CLEANUP_SCRIPT_NAME"

log() {
  echo "$(date '+%Y-%m-%d %H:%M:%S') | $1" | tee -a "$LOG_FILE"
}

fail() {
  log "ERROR: $1"
  exit 1
}

require_root() {
  if [[ "$(id -u)" -ne 0 ]]; then
    fail "Script harus dijalankan dengan sudo/root."
  fi
}

download_file() {
  local url="$1"
  local output="$2"

  log "Download: $url"
  /usr/bin/curl -fL --connect-timeout 15 --max-time 600 "$url" -o "$output" >>"$LOG_FILE" 2>&1 || fail "Gagal download $url"
  [[ -s "$output" ]] || fail "File hasil download kosong: $output"
}

verify_server() {
  log "Cek akses Munki repo: $MUNKI_REPO_URL"
  /usr/bin/curl -I -f --connect-timeout 10 --max-time 30 "$MUNKI_REPO_URL" >>"$LOG_FILE" 2>&1 || fail "Munki repo tidak bisa diakses: $MUNKI_REPO_URL"

  log "Cek manifest: $MUNKI_REPO_URL/manifests/$CLIENT_ID"
  /usr/bin/curl -I -f --connect-timeout 10 --max-time 30 "$MUNKI_REPO_URL/manifests/$CLIENT_ID" >>"$LOG_FILE" 2>&1 || fail "Manifest tidak ditemukan: $CLIENT_ID"
}

prepare_files() {
  log "Menyiapkan work dir: $WORK_DIR"
  /bin/rm -rf "$WORK_DIR"
  /bin/mkdir -p "$WORK_DIR"

  download_file "$BOOTSTRAP_URL/$MUNKI_PKG_NAME" "$MUNKI_PKG"
  download_file "$BOOTSTRAP_URL/$SETUP_SCRIPT_NAME" "$SETUP_SCRIPT"
  download_file "$BOOTSTRAP_URL/$CLEANUP_SCRIPT_NAME" "$CLEANUP_SCRIPT"

  /bin/chmod +x "$SETUP_SCRIPT" "$CLEANUP_SCRIPT"
}

run_setup() {
  log "Menjalankan setup Munki one-time"
  /bin/bash "$SETUP_SCRIPT" \
    -c "$CLIENT_ID" \
    -r "$MUNKI_REPO_URL" \
    -p "$MUNKI_PKG" \
    -x "$CLEANUP_SCRIPT" \
    -u "$UNATTENDED" \
    -d "$CLEANUP_DELAY" >>"$LOG_FILE" 2>&1

  local rc=$?
  if [[ "$rc" -ne 0 ]]; then
    fail "Setup Munki gagal. Exit code: $rc"
  fi

  log "Setup Munki selesai."
}

show_summary() {
  log "===== SUMMARY ====="
  log "Server URL       : $SERVER_URL"
  log "Bootstrap URL    : $BOOTSTRAP_URL"
  log "Munki Repo URL   : $MUNKI_REPO_URL"
  log "ClientIdentifier : $CLIENT_ID"
  log "Cleanup delay    : $CLEANUP_DELAY detik"
  log "Log file         : $LOG_FILE"
}

main() {
  require_root
  : > "$LOG_FILE"

  show_summary
  verify_server
  prepare_files
  run_setup

  log "Bootstrap selesai. Cleanup akan berjalan sesuai delay jika setup script menjadwalkannya."
}

main "$@"
