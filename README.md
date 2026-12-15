# Munki Server Setup

Installer macOS satu-klik untuk menyiapkan Mac baru sebagai **server Munki**.

Repo ini **mandiri**: script bootstrap ikut di-commit, biner pihak ketiga
(munkitools, MunkiAdmin) diunduh otomatis saat build.

## Isi installer

`MunkiServer-<ver>.pkg` — double-click, masukin password admin, selesai.

Yang dipasang otomatis (postinstall sebagai root):

- **munkitools** — `makecatalogs`, `munkiimport`, `managedsoftwareupdate`, `manifestutil`
- **MunkiAdmin.app** — GUI pengelola repo
- **Repo kosong** di `/Library/WebServer/Documents/munki_repo/`
  - 5 folder: `catalogs`, `manifests`, `pkgs`, `pkgsinfo`, `icons`
  - catalog `production` + `all` (array kosong)
  - manifest `macOS-Office` (catalogs: production, managed_installs: [])
  - owner: user console, group `admin`, group-writable
- **Bootstrap** di `/Library/WebServer/Documents/munki_bootstrap/`
  - `bootstrap_client.sh`, `setup_munki_client_onetime_v8.sh`, `munki_client_cleanup_after_60s_v10.sh`, `munkitools-*.pkg`
- **Apache** dinyalakan, Directory block ditambah ke `httpd.conf`, serve repo di port 80
- **Helper** di `/usr/local/munki-server/`
  - `verify.sh` — cek 12 syarat, exit 0 kalau semua OK
  - `update-server-ip.sh` — refresh IP di `CLIENT-INSTALL.txt` kalau DHCP berubah

## Build

```
./build.sh
```

Biner diunduh otomatis dari GitHub releases resmi:

| Bahan | Sumber | Versi default |
|---|---|---|
| munkitools | `munki/munki` | rilis stabil terbaru |
| MunkiAdmin | `hjuutilainen/munkiadmin` | rilis stabil terbaru (prerelease dilewati) |
| bootstrap scripts | `./bootstrap/` di repo ini | — |

Hasil: `dist/MunkiServer-1.0.pkg` (~25 MB).

### Pilihan build

```bash
VER=1.1 ./build.sh                                  # versi installer
MUNKI_TOOLS_VERSION=7.4.2 ./build.sh                # pin versi munkitools
MUNKIADMIN_VERSION=1.10.1 ./build.sh                # pin versi MunkiAdmin
USE_LOCAL=1 ./build.sh                              # offline: pakai bahan di mesin
```

`USE_LOCAL=1` mengambil dari:

```
/Library/WebServer/Documents/munki_bootstrap/munkitools-*.pkg
/Applications/MunkiAdmin.app
```

Unduhan di-cache di `build/cache/`, jadi build berikutnya tidak unduh ulang
kecuali `build/` dihapus.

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

## Ambil dari GitHub

Repo **private**, jadi butuh auth. Via `gh`:

```
gh release download v1.0 -R february24-rfa/munki-server-builder -O MunkiServer.pkg
```

Lewat `curl` + token (private asset harus lewat API, bukan `/releases/download/`):

```
ASSET_ID=$(gh api repos/february24-rfa/munki-server-builder/releases/tags/v1.0 --jq '.assets[0].id')
curl -fsSL -H "Authorization: token $TOKEN" -H "Accept: application/octet-stream" \
  -o MunkiServer.pkg \
  https://api.github.com/repos/february24-rfa/munki-server-builder/releases/assets/$ASSET_ID
```

Cara tercepat di LAN: pkg sudah di-serve Apache Mac server —

```
curl -fsSL -o MunkiServer.pkg http://<SERVER_IP>/munki_bootstrap/MunkiServer-1.0.pkg
```

## Setelah install

Buka MunkiAdmin, drag `.dmg`/`.pkg`, Save. Atau CLI:

```
/usr/local/munki/munkiimport /path/app.dmg --catalog production
/usr/local/munki/makecatalogs
```

Perintah untuk client:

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
- `makecatalogs` dilewati untuk repo kosong supaya catalog placeholder tidak terhapus.
- Log: `/var/log/munki-server-setup.log`
