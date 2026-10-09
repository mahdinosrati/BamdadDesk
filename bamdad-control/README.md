# BamdadDesk Control

English-default, English/Persian web administration for the BamdadDesk Windows client. Persian uses locally bundled Vazirmatn (the current Vazir font family), with RTL layout. No external font CDN is required.

This service manages policy and updates. It does **not** replace the RustDesk hbbs/hbbr remote desktop servers, and does not implement browser-based remote desktop sessions.

- [راهنمای نصب و مدیریت فارسی](../docs/bamdad/PANEL.fa.md)
- [Windows client build guide](../docs/bamdad/BUILD.fa.md)
- [Architecture and trust model](../docs/bamdad/MANAGEMENT.fa.md)
- [Release validation and limitations](../docs/bamdad/VALIDATION.md)

## Features

- Administrator sign-in with Argon2 password hashes, expiring HttpOnly sessions, CSRF checks and login rate limits.
- Server-enforced permissions for inventory, device/group changes, enrollment, policies, releases, administrators and audit.
- Group-scoped administrators, device details, desktop launch links, connection events and dashboard charts.
- Global, group and device policy overrides; configurable remote password methods and permissions.
- Expiring, limited-use enrollment tokens; separate device credentials stored as hashes on the panel.
- Ed25519-signed, device-bound, revisioned policies. Heartbeat and client-reported applied revision are displayed separately.
- Windows EXE upload, monotonic version publication, signed manifests and SHA256 verification. Client installation requires an explicit user action.
- SQLite WAL persistence, append-only application audit records and HTTPS via Caddy.

## Local development

Python 3.12:

```sh
python -m venv .venv
. .venv/bin/activate
pip install -r requirements.lock
python -m control.bootstrap
BAMDAD_DEV_HTTP=1 uvicorn control.app:create_app --factory --host 127.0.0.1 --port 8791
```

On Windows use `.venv\Scripts\Activate.ps1` and set `$env:BAMDAD_DEV_HTTP='1'`. HTTP mode is for loopback development only. The managed Windows agent intentionally refuses HTTP.

```sh
pip install -r requirements-dev.txt
python -m pytest -q
python export_schema.py
```

`policy-schema.json` is embedded by the Rust client. Regenerate it after changing the option catalog and build the client again. Tests check that the schema and panel catalog match.

## Linux installation

The interactive `install.sh` supports **Ubuntu Server 22.04/24.04 LTS**, with root/sudo, working DNS and available inbound TCP 80/443. It asks for the panel domain, TLS email, data directory, repository URL, release reference and initial administrator credentials. It installs prerequisites and builds the panel locally with Docker Compose. Existing data is never overwritten by this initial installer.

After the repository is published, replace the placeholders with that repository and an immutable release tag:

```sh
curl --proto '=https' --tlsv1.2 -fsSL https://raw.githubusercontent.com/OWNER/REPO/TAG/bamdad-control/install.sh -o /tmp/bamdad-install.sh && sudo bash /tmp/bamdad-install.sh
```

For the private `mahdinosrati/BamdadDesk` repository, download the `install.sh` release asset from an authenticated browser, transfer it to the server and run `sudo bash install.sh`. Enter repository `https://github.com/mahdinosrati/BamdadDesk.git` and release `v1.6.0-pilot.1`. The installer prompts secretly for an optional read-only GitHub token; scope a fine-grained token to this repository with Contents: Read. A temporary askpass helper reads it from the process environment; the token is not embedded in the URL, saved in Git configuration or written into that helper. It is discarded after clone/fetch. Blank input uses existing Git authentication. Private repositories cannot use the unauthenticated curl example above.

## Enrollment

1. Set the ID server, relay and public key in **Access policies → Entire organization**.
2. Create a token in **Enroll devices**, choosing group, validity and maximum devices.
3. Install the managed BamdadDesk Windows build on an authorized workstation.
4. Run `branding/bamdad/Register-Client.ps1` as Windows administrator and enter the HTTPS origin, policy public key and token.
5. Wait for the device heartbeat and applied policy revision. Enrollment alone is not evidence that settings were applied.

Management polling requires the installed Windows service. Existing unmodified RustDesk clients do not enroll automatically. The Windows credential file is accessible only to SYSTEM and local administrators; ordinary users can read the signed policy/cache and verified update artifacts.

## Operations

From `/opt/bamdaddesk-control/source/bamdad-control`:

```sh
sudo docker compose ps
sudo docker compose logs --tail 100 api caddy
sudo bash backup.sh /srv/bamdad-backups
```

Keep the database, signing key and release directory together in backups. Losing the signing key requires explicit trust re-enrollment; do not silently rotate it. Never commit `.env`, `data/`, private build settings, backups or enrollment tokens.

The Python dependencies used in local tests are pinned in `requirements.lock`. Base container tags and Docker apt packages follow their supported upstream series; pin image digests and apt versions in your deployment if byte-for-byte deployment reproducibility is required.
