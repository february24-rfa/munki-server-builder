#!/bin/bash
# build.sh — rakit MunkiServer-<ver>.pkg
#
# Mandiri: biner (munkitools, MunkiAdmin) diunduh otomatis kalau tidak ada lokal.
# Script bootstrap diambil dari ./bootstrap/ di repo ini.
#
# Pemakaian:
#   ./build.sh
#   VER=1.1 ./build.sh
#   MUNKI_TOOLS_VERSION=7.4.2 MUNKIADMIN_VERSION=1.10.1 ./build.sh
#   USE_LOCAL=1 ./build.sh     # pakai bahan yang sudah ada di mesin (offline)
set -eu

cd "$(dirname "$0")"

VER="${VER:-1.0}"
PKGID="${PKGID:-com.gdn.munkiserver}"
APP_NAME="Munki Server Setup"

# versi biner — kosong = ambil rilis stabil terbaru
MUNKI_TOOLS_VERSION="${MUNKI_TOOLS_VERSION:-}"
MUNKIADMIN_VERSION="${MUNKIADMIN_VERSION:-}"
USE_LOCAL="${USE_LOCAL:-0}"

OUT="dist"
STAGE="build/stage"
# cache di luar build/ — `rm -rf build` tidak boleh menghapus unduhan
CACHE=".cache"

die() { echo "FAIL: $1" >&2; exit 1; }
note() { echo "  $1"; }

# --- sumber lokal (kalau ada, lebih cepat & offline) ---
LOCAL_BOOTSTRAP="/Library/WebServer/Documents/munki_bootstrap"
LOCAL_APP="/Applications/MunkiAdmin.app"

# GitHub API tanpa auth — cukup untuk beberapa request
api() { curl -fsSL --connect-timeout 15 --max-time 120 "https://api.github.com/repos/$1" ; }

resolve_tools_url() {
  local json tag
  if [[ -n "$MUNKI_TOOLS_VERSION" ]]; then
    json=$(api "munki/munki/releases/tags/v$MUNKI_TOOLS_VERSION") \
      || die "tag munkitools v$MUNKI_TOOLS_VERSION tidak ditemukan"
  else
    json=$(api "munki/munki/releases/latest") || die "gagal ambil rilis Munki terbaru"
  fi
  echo "$json" | grep -o 'https://[^"]*munkitools-[0-9.]*\.pkg' | head -1
}

resolve_admin_url() {
  local json
  if [[ -n "$MUNKIADMIN_VERSION" ]]; then
    json=$(api "hjuutilainen/munkiadmin/releases/tags/v$MUNKIADMIN_VERSION") \
      || die "tag MunkiAdmin v$MUNKIADMIN_VERSION tidak ditemukan"
  else
    # rilis stabil terbaru: lewati prerelease
    json=$(api "hjuutilainen/munkiadmin/releases") || die "gagal ambil rilis MunkiAdmin"
    json=$(echo "$json" | python3 -c '
import json,sys
for r in json.load(sys.stdin):
    if r.get("prerelease"): continue
    for a in r.get("assets", []):
        if a["name"].endswith(".dmg"):
            print(json.dumps({"assets":[a]})); sys.exit(0)
sys.exit(1)
') || die "tidak ada rilis stabil MunkiAdmin"
  fi
  echo "$json" | grep -o 'https://[^"]*MunkiAdmin-[0-9.]*\.dmg' | head -1
}

fetch() {
  local url="$1" dest="$2"
  [[ -s "$dest" ]] && { note "cache hit: $(basename "$dest")"; return 0; }
  note "unduh $(basename "$dest") ..."
  curl -fL --connect-timeout 15 --max-time 900 --progress-bar -o "$dest.part" "$url" \
    || die "gagal unduh $url"
  mv "$dest.part" "$dest"
  note "ok: $(basename "$dest") ($(du -h "$dest" | cut -f1))"
}

rm -rf build "$OUT"
mkdir -p "$STAGE/Library/WebServer/Documents/munki_bootstrap" \
         "$STAGE/Applications" "$OUT/scripts" "$CACHE"

# ---------- 1. script bootstrap (dari repo) ----------
[[ -d bootstrap ]] || die "folder bootstrap/ tidak ada"
cp bootstrap/*.sh "$STAGE/Library/WebServer/Documents/munki_bootstrap/"
chmod 755 "$STAGE/Library/WebServer/Documents/munki_bootstrap/"*.sh
note "bootstrap scripts: $(ls bootstrap/*.sh | wc -l | tr -d ' ') file"

# ---------- 2. munkitools pkg ----------
TOOLS_PKG=""
if [[ "$USE_LOCAL" == "1" && -d "$LOCAL_BOOTSTRAP" ]]; then
  TOOLS_PKG=$(find "$LOCAL_BOOTSTRAP" -maxdepth 1 -name 'munkitools-*.pkg' | head -1)
  [[ -n "$TOOLS_PKG" ]] && note "munkitools: pakai lokal"
fi
if [[ -z "$TOOLS_PKG" ]]; then
  URL=$(resolve_tools_url)
  [[ -n "$URL" ]] || die "URL munkitools tidak ditemukan"
  TOOLS_PKG="$CACHE/$(basename "$URL")"
  fetch "$URL" "$TOOLS_PKG"
fi
cp "$TOOLS_PKG" "$STAGE/Library/WebServer/Documents/munki_bootstrap/"

# ---------- 3. MunkiAdmin.app ----------
MNT=""
# return 0 wajib: trap EXIT menimpa exit status script kalau test gagal
cleanup_mnt() { [[ -n "${MNT:-}" && -d "${MNT:-}" ]] && hdiutil detach "$MNT" -quiet 2>/dev/null; return 0; }
trap cleanup_mnt EXIT

if [[ "$USE_LOCAL" == "1" && -d "$LOCAL_APP" ]]; then
  cp -R "$LOCAL_APP" "$STAGE/Applications/"
  note "MunkiAdmin: pakai lokal"
else
  URL=$(resolve_admin_url)
  [[ -n "$URL" ]] || die "URL MunkiAdmin tidak ditemukan"
  DMG="$CACHE/$(basename "$URL")"
  fetch "$URL" "$DMG"
  MNT=$(mktemp -d)
  hdiutil attach "$DMG" -nobrowse -readonly -mountpoint "$MNT" -quiet \
    || die "gagal mount $DMG"
  [[ -d "$MNT/MunkiAdmin.app" ]] || die "MunkiAdmin.app tidak ada di dalam dmg"
  cp -R "$MNT/MunkiAdmin.app" "$STAGE/Applications/"
  hdiutil detach "$MNT" -quiet; MNT=""
  note "MunkiAdmin: dipasang ke stage"
fi

# nama pkg di script harus persis sama dengan file yang dibundel
PKGFILE=$(cd "$STAGE/Library/WebServer/Documents/munki_bootstrap" && ls munkitools-*.pkg)
sed -i '' -E "s|^MUNKI_PKG_NAME=.*|MUNKI_PKG_NAME=\"$PKGFILE\"|" \
  "$STAGE/Library/WebServer/Documents/munki_bootstrap/bootstrap_client.sh"
# client wajib pass SERVER_URL — buang default IP hardcode
sed -i '' -E 's|^SERVER_URL="\$\{SERVER_URL:-[^}]*\}"|SERVER_URL="${SERVER_URL:-}"|' \
  "$STAGE/Library/WebServer/Documents/munki_bootstrap/bootstrap_client.sh"

grep -q "MUNKI_PKG_NAME=\"$PKGFILE\"" "$STAGE/Library/WebServer/Documents/munki_bootstrap/bootstrap_client.sh" \
  || die "sed MUNKI_PKG_NAME gagal"
grep -q 'SERVER_URL="${SERVER_URL:-}"' "$STAGE/Library/WebServer/Documents/munki_bootstrap/bootstrap_client.sh" \
  || die "sed SERVER_URL gagal"

# ---------- 4. postinstall ----------
cp scripts/postinstall "$OUT/scripts/postinstall"
chmod 755 "$OUT/scripts/postinstall"

pkgbuild --root "$STAGE" \
  --identifier "$PKGID" \
  --version "$VER" \
  --scripts "$OUT/scripts" \
  --install-location / \
  "$OUT/munkiserver-component.pkg"

# ---------- 5. distribution ----------
cat > "$OUT/distribution.xml" <<EOF
<?xml version="1.0" encoding="utf-8"?>
<installer-gui-script minSpecVersion="2">
  <title>$APP_NAME</title>
  <organization>$PKGID</organization>
  <domains enable_localSystem="true" enable_currentUserHome="false" enable_anywhere="false"/>
  <options customize="never" require-scripts="true" hostArchitectures="x86_64,arm64"/>
  <welcome file="welcome.html" mime-type="text/html"/>
  <conclusion file="conclusion.html" mime-type="text/html"/>
  <choices-outline>
    <line choice="default">
      <line choice="$PKGID"/>
    </line>
  </choices-outline>
  <choice id="default"/>
  <choice id="$PKGID" visible="false">
    <pkg-ref id="$PKGID"/>
  </choice>
  <pkg-ref id="$PKGID" version="$VER" onConclusion="none">munkiserver-component.pkg</pkg-ref>
</installer-gui-script>
EOF

mkdir -p "$OUT/resources"
cat > "$OUT/resources/welcome.html" <<'EOF'
<html><head><meta charset="utf-8"></head><body style="font-family:-apple-system,Helvetica;font-size:13px">
<h2>Munki Server Setup</h2>
<p>Installer ini menyiapkan Mac ini sebagai <b>server Munki</b>:</p>
<ul>
  <li><b>munkitools</b> — makecatalogs, munkiimport, managedsoftwareupdate</li>
  <li><b>MunkiAdmin.app</b> — GUI pengelola repo</li>
  <li><b>Repo kosong</b> di <code>/Library/WebServer/Documents/munki_repo</code> + catalog <code>production</code> + manifest <code>macOS-Office</code></li>
  <li><b>Bootstrap</b> di <code>/Library/WebServer/Documents/munki_bootstrap</code></li>
  <li><b>Apache</b> dinyalakan, siap serve repo di port 80</li>
</ul>
<p>Setelah selesai, tinggal drag app (.dmg/.pkg) ke MunkiAdmin, atau:</p>
<pre style="background:#f4f4f4;padding:8px;font-size:11px">/usr/local/munki/munkiimport /path/app.dmg --catalog production
/usr/local/munki/makecatalogs</pre>
<p>Perintah untuk client akan muncul di akhir instalasi.</p>
</body></html>
EOF

cat > "$OUT/resources/conclusion.html" <<'EOF'
<html><head><meta charset="utf-8"></head><body style="font-family:-apple-system,Helvetica;font-size:13px">
<h2>Server Munki siap.</h2>
<p>IP server &amp; perintah untuk client ada di:</p>
<pre style="background:#f4f4f4;padding:8px;font-size:11px">cat /Library/WebServer/Documents/munki_bootstrap/CLIENT-INSTALL.txt</pre>
<p>Konfirmasi repo bisa diakses dari browser:</p>
<pre style="background:#f4f4f4;padding:8px;font-size:11px">http://localhost/munki_repo/</pre>
<p>Log instalasi: <code>/var/log/munki-server-setup.log</code></p>
</body></html>
EOF

productbuild --distribution "$OUT/distribution.xml" \
  --resources "$OUT/resources" \
  --package-path "$OUT" \
  "$OUT/MunkiServer-$VER.pkg"

rm -f "$OUT/munkiserver-component.pkg" "$OUT/distribution.xml"
rm -rf "$OUT/resources"

echo "OK: $(pwd)/$OUT/MunkiServer-$VER.pkg  ($(du -h "$OUT/MunkiServer-$VER.pkg" | cut -f1))"
