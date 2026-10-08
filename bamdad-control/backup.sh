#!/usr/bin/env bash
set -Eeuo pipefail
umask 077
[[ ${EUID} -eq 0 ]] || { echo 'Run with sudo'; exit 1; }
cd -- "$(dirname -- "${BASH_SOURCE[0]}")"
[[ -f .env ]] || { echo 'Missing deployment .env'; exit 1; }
bamdad_destination=${1:?Usage: sudo bash backup.sh /absolute/backup/directory}
[[ "$bamdad_destination" == /* ]] || { echo 'Backup destination must be absolute'; exit 1; }
# The installer creates this file with validated values and root-only permissions.
source .env
[[ -d "$BAMDAD_DATA_DIR" && "$BAMDAD_DATA_DIR" != / ]] || { echo 'Invalid data directory'; exit 1; }
install -d -m 0700 "$bamdad_destination"
bamdad_archive="$bamdad_destination/bamdad-$(date -u +%Y%m%dT%H%M%SZ).tar.gz"
[[ ! -e "$bamdad_archive" ]] || { echo 'Backup name already exists'; exit 1; }
docker compose stop api
trap 'docker compose start api >/dev/null' EXIT
tar -czf "$bamdad_archive" -C "$BAMDAD_DATA_DIR" .
sha256sum "$bamdad_archive" > "$bamdad_archive.sha256"
printf 'Backup saved: %s\nKeep a separate protected copy of .env and the deployed Git commit.\n' "$bamdad_archive"
