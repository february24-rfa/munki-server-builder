# Munki Server Setup

Installer macOS satu-klik untuk menyiapkan Mac baru sebagai **server Munki**.

## Isi installer

`MunkiServer-<ver>.pkg` — double-click, masukin password admin, selesai.

Yang dipasang otomatis (postinstall sebagai root):

- **munkitools** 7.1.0 — `makecatalogs`, `munkiimport`, `managedsoftwareupdate`, `manifestutil`
- **MunkiAdmin.app** — GUI pengelola repo
- **Repo kosong** di `/Library/WebServer/Documents/munki_repo/`
  - 5 folder: `catalogs`, `manifests`, `pkgs`, `pkgsinfo`, `icons`
  - catalog `production` + `all` (array kosong)
  - manifest `macOS-Office` (catalogs: production, managed_installs: [])
- **Bootstrap** di `/Library/WebServer/Documents/munki_bootstrap/`
  - `bootstrap_client.sh`, `setup_munki_client_onetime_v8.sh`, `munki_client_cleanup_after_60s_v10.sh`, `munkitools-*.pkg`
- **Apache** dinyalakan, Directory block ditambah ke `httpd.conf`, serve repo di port 80
- **Helper** di `/usr/local/munki-server/`
  - `verify.sh` — cek 12 syarat, exit 0 kalau semua OK
  - `update-server-ip.sh` — refresh IP di `CLIENT-INSTALL.txt` kalau DHCP berubah

## Build

Butuh source di mesin yang sudah punya Munki repo + MunkiAdmin:

```
/Library/WebServer/Documents/munki_bootstrap/   # script + munkitools pkg
/Applications/MunkiAdmin.app
```

Lalu:

```
./build.sh
```

Hasil: `dist/MunkiServer-1.0.pkg` (~29 MB). Versi bisa di-override:

```
VER=1.1 ./build.sh
```

## Install di Mac target

Paling mulus via CLI — Gatekeeper dilewati:

```
sudo installer -pkg MunkiServer-1.0.pkg -target /
sudo /usr/local/munki-server/verify.sh
```

Kalau lewat GUI (double-click) dan muncul "unidentified developer":

```
xattr -d com.apple.quarantine MunkiServer-1.0.pkg
```

## Setelah install

Buka MunkiAdmin, drag `.dmg`/`.pkg`, Save. Atau CLI:

```
/usr/local/munki/munkiimport /path/app.dmg --catalog production
/usr/local/munki/makecatalogs
```

Perintah untuk client ada di:

```
cat /Library/WebServer/Documents/munki_bootstrap/CLIENT-INSTALL.txt
```

Client install satu baris:

```
curl -fsSL http://<SERVER_IP>/munki_bootstrap/bootstrap_client.sh | \
  sudo SERVER_URL="http://<SERVER_IP>" CLIENT_ID="macOS-Office" bash
```

## Catatan

- Pkg **unsigned** — tidak ada Developer ID Installer cert. Pakai `sudo installer` atau `xattr -d`.
- Universal binary (`x86_64,arm64`).
- Postinstall **idempotent**: kalau repo sudah ada, ownership tidak diubah dan catalog tidak ditimpa.
- `makecatalogs` melewatkan repo kosong supaya catalog placeholder tidak terhapus.
- Log: `/var/log/munki-server-setup.log`
