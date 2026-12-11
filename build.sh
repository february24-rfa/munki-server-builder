#!/bin/bash
# build.sh — bikin MunkiServer.pkg yang self-contained
# Hasil: dist/MunkiServer-<ver>.pkg  (~34MB)
set -eu

cd "$(dirname "$0")"

VER="${VER:-1.0}"
APP_NAME="Munki Server Setup"
PKGID="com.gdn.munkiserver"
OUT="dist"
STAGE="build/stage"

SRC_BOOTSTRAP="/Library/WebServer/Documents/munki_bootstrap"
SRC_APP="/Applications/MunkiAdmin.app"

[[ -d "$SRC_BOOTSTRAP" ]] || { echo "FAIL: $SRC_BOOTSTRAP tidak ada"; exit 1; }
[[ -d "$SRC_APP" ]] || { echo "FAIL: $SRC_APP tidak ada"; exit 1; }

rm -rf build "$OUT"
mkdir -p "$STAGE/Library/WebServer/Documents/munki_bootstrap" "$STAGE/Applications" "$OUT/scripts"

# --- payload: bootstrap tools + MunkiAdmin ---
cp "$SRC_BOOTSTRAP"/*.sh "$SRC_BOOTSTRAP"/munkitools-*.pkg "$STAGE/Library/WebServer/Documents/munki_bootstrap/"
cp -R "$SRC_APP" "$STAGE/Applications/"
chmod 755 "$STAGE/Library/WebServer/Documents/munki_bootstrap/"*.sh*

# nama pkg di script harus persis sama dengan file yang dibundel
PKGFILE=$(cd "$STAGE/Library/WebServer/Documents/munki_bootstrap" && ls munkitools-*.pkg)
CLEANUP="munki_client_cleanup_after_60s_v10.sh"
SETUP="setup_munki_client_onetime_v8.sh"

sed -i '' -E "s|^MUNKI_PKG_NAME=.*|MUNKI_PKG_NAME=\"$PKGFILE\"|" \
  "$STAGE/Library/WebServer/Documents/munki_bootstrap/bootstrap_client.sh"
# buang default IP hardcode: client wajib pass SERVER_URL
sed -i '' -E 's|^SERVER_URL="\$\{SERVER_URL:-[^}]*\}"|SERVER_URL="${SERVER_URL:-}"|' \
  "$STAGE/Library/WebServer/Documents/munki_bootstrap/bootstrap_client.sh"

# verifikasi sed kena
grep -q "MUNKI_PKG_NAME=\"$PKGFILE\"" "$STAGE/Library/WebServer/Documents/munki_bootstrap/bootstrap_client.sh" \
  || { echo "FAIL: sed MUNKI_PKG_NAME"; exit 1; }
grep -q 'SERVER_URL="${SERVER_URL:-}"' "$STAGE/Library/WebServer/Documents/munki_bootstrap/bootstrap_client.sh" \
  || { echo "FAIL: sed SERVER_URL"; exit 1; }

cp scripts/postinstall "$OUT/scripts/postinstall"
chmod 755 "$OUT/scripts/postinstall"

# --- scripts pkg ---
pkgbuild --root "$STAGE" \
  --identifier "$PKGID" \
  --version "$VER" \
  --scripts "$OUT/scripts" \
  --install-location / \
  "$OUT/munkiserver-component.pkg"

# --- distribution ---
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