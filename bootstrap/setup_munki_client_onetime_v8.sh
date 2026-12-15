#!/bin/bash
# Munki client setup for one-time deployment v8
set -u

LOG_FILE="/var/log/munki-client-setup.log"
MUNKI_PREFS="/Library/Preferences/ManagedInstalls"
MUNKI_BIN="/usr/local/munki/managedsoftwareupdate"

log() { echo "$(date '+%Y-%m-%d %H:%M:%S')  $1" | tee -a "$LOG_FILE"; }
fail() { log "ERROR: $1"; exit 1; }
require_root() { [[ "$(id -u)" -eq 0 ]] || fail "Script harus dijalankan sebagai root / sudo."; }

install_munkitools_if_needed() {
  local pkg_path="$1"
  if [[ -x "$MUNKI_BIN" ]]; then log "Munkitools sudah terpasang."; return 0; fi
  [[ -f "$pkg_path" ]] || fail "Munkitools pkg tidak ditemukan di: $pkg_path"
  log "Munkitools belum ada. Menginstall dari: $pkg_path"
  /usr/sbin/installer -pkg "$pkg_path" -target / >>"$LOG_FILE" 2>&1 || fail "Gagal install Munkitools."
  [[ -x "$MUNKI_BIN" ]] || fail "Install selesai, tapi managedsoftwareupdate masih tidak ditemukan."
  log "Munkitools berhasil diinstall."
}

write_munki_config() {
  local client_id="$1" repo_url="$2" unattended="$3"
  log "Menulis konfigurasi Munki..."
  /usr/bin/defaults write "$MUNKI_PREFS" ClientIdentifier "$client_id"
  /usr/bin/defaults write "$MUNKI_PREFS" SoftwareRepoURL "$repo_url"
  /usr/bin/defaults write "$MUNKI_PREFS" InstallOnlyUnattended -bool "$unattended"
  log "Konfigurasi berhasil ditulis."
}

test_repo() { log "Menguji akses repo: $1"; /usr/bin/curl -I --max-time 10 "$1" >>"$LOG_FILE" 2>&1 || fail "Repo URL tidak bisa diakses: $1"; log "Repo URL dapat diakses."; }
run_munki_check() { log "Menjalankan managedsoftwareupdate --checkonly --verbose"; "$MUNKI_BIN" --checkonly --verbose >>"$LOG_FILE" 2>&1 || fail "managedsoftwareupdate check gagal."; log "managedsoftwareupdate check selesai."; }
run_munki_install() { log "Menjalankan managedsoftwareupdate --installonly --verbose"; "$MUNKI_BIN" --installonly --verbose >>"$LOG_FILE" 2>&1 || fail "managedsoftwareupdate installonly gagal."; log "managedsoftwareupdate installonly selesai."; }

schedule_cleanup_as_root() {
  local cleanup_script="$1" delay="$2"
  if [[ -z "$cleanup_script" || "$cleanup_script" == "none" ]]; then log "Cleanup tidak dijadwalkan."; return 0; fi
  [[ -f "$cleanup_script" ]] || fail "Cleanup script tidak ditemukan di client: $cleanup_script"
  /bin/chmod +x "$cleanup_script" >>"$LOG_FILE" 2>&1 || fail "Tidak bisa chmod cleanup script."
  log "Menjadwalkan cleanup dalam $delay detik: $cleanup_script"
  /usr/bin/nohup /bin/bash "$cleanup_script" "$delay" >>/tmp/munki-cleanup-launch.log 2>&1 &
  log "Cleanup berhasil dijadwalkan."
}

usage() { echo "Usage: sudo $0 -c CLIENT_ID -r REPO_URL [-p pkg] [-u true|false] [-i true|false] [-x cleanup.sh] [-d seconds]"; }

CLIENT_ID=""; REPO_URL=""; PKG_PATH="./Munkitools-7.1.05683.pkg"; UNATTENDED="true"; RUN_INSTALL="true"; CLEANUP_SCRIPT="none"; CLEANUP_DELAY="60"
while getopts ":c:r:p:u:i:x:d:h" opt; do
  case "$opt" in
    c) CLIENT_ID="$OPTARG" ;; r) REPO_URL="$OPTARG" ;; p) PKG_PATH="$OPTARG" ;; u) UNATTENDED="$OPTARG" ;; i) RUN_INSTALL="$OPTARG" ;; x) CLEANUP_SCRIPT="$OPTARG" ;; d) CLEANUP_DELAY="$OPTARG" ;; h) usage; exit 0 ;; \?) usage; fail "Opsi tidak dikenal: -$OPTARG" ;; :) usage; fail "Opsi -$OPTARG butuh value." ;;
  esac
done

require_root
[[ -n "$CLIENT_ID" ]] || fail "CLIENT_ID wajib diisi."
[[ -n "$REPO_URL" ]] || fail "REPO_URL wajib diisi."
[[ "$UNATTENDED" == "true" || "$UNATTENDED" == "false" ]] || fail "Nilai -u hanya boleh true atau false."
[[ "$RUN_INSTALL" == "true" || "$RUN_INSTALL" == "false" ]] || fail "Nilai -i hanya boleh true atau false."
[[ "$CLEANUP_DELAY" =~ ^[0-9]+$ ]] || fail "Cleanup delay harus angka."
touch "$LOG_FILE" || fail "Tidak bisa menulis log ke $LOG_FILE"

log "===== Mulai setup Munki client one-time v8 ====="
log "ClientIdentifier: $CLIENT_ID"
log "SoftwareRepoURL: $REPO_URL"
log "InstallOnlyUnattended: $UNATTENDED"
log "RunInstallOnly: $RUN_INSTALL"
log "Pkg path: $PKG_PATH"
log "Cleanup script: $CLEANUP_SCRIPT"
log "Cleanup delay: $CLEANUP_DELAY"
install_munkitools_if_needed "$PKG_PATH"
write_munki_config "$CLIENT_ID" "$REPO_URL" "$UNATTENDED"
test_repo "$REPO_URL"
run_munki_check
[[ "$RUN_INSTALL" == "true" ]] && run_munki_install
schedule_cleanup_as_root "$CLEANUP_SCRIPT" "$CLEANUP_DELAY"
log "===== Setup Munki client one-time v8 selesai ====="
exit 0
