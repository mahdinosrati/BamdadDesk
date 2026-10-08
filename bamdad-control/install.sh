#!/usr/bin/env bash
set -Eeuo pipefail
umask 077
trap 'printf "\nInstallation stopped at line %s. Existing data was not deleted.\n" "$LINENO" >&2' ERR
[[ ${EUID} -eq 0 ]] || { echo 'Run with sudo bash install.sh'; exit 1; }
[[ -r /dev/tty ]] || { echo 'An interactive terminal is required.'; exit 1; }
source /etc/os-release
[[ "$ID" == ubuntu && ( "$VERSION_ID" == 22.04 || "$VERSION_ID" == 24.04 ) ]] || {
  echo 'This installer supports Ubuntu Server 22.04 and 24.04 LTS only.'; exit 1;
}
printf 'BamdadDesk Control — initial installation\nA dedicated host with ports 80/443 available is recommended.\n'
read -r -p 'Panel DNS name (example: desk.example.com): ' bamdad_domain </dev/tty
[[ "$bamdad_domain" =~ ^([a-zA-Z0-9]([a-zA-Z0-9-]*[a-zA-Z0-9])?\.)+[a-zA-Z]{2,63}$ ]] || { echo 'Invalid DNS name'; exit 1; }
read -r -p 'Email for HTTPS certificate notices: ' bamdad_email </dev/tty
[[ "$bamdad_email" =~ ^[a-zA-Z0-9._%+-]+@[a-zA-Z0-9.-]+\.[a-zA-Z]{2,}$ ]] || { echo 'Invalid email'; exit 1; }
read -r -p 'Data directory [/var/lib/bamdaddesk-control]: ' bamdad_data </dev/tty
bamdad_data=${bamdad_data:-/var/lib/bamdaddesk-control}
[[ "$bamdad_data" =~ ^/(var/lib|srv)/[a-zA-Z0-9_-]+$ ]] || { echo 'Use a dedicated directory directly under /var/lib or /srv.'; exit 1; }
if [[ -e "$bamdad_data" ]]; then
  echo 'Data directory already exists. Use the documented upgrade/restore workflow; initial installation will not overwrite it.'; exit 1
fi
bamdad_source=/opt/bamdaddesk-control/source
[[ ! -e "$bamdad_source" ]] || { echo 'Source already exists. Use the upgrade workflow.'; exit 1; }
read -r -p 'GitHub repository HTTPS URL (without credentials): ' bamdad_repo </dev/tty
[[ "$bamdad_repo" =~ ^https://github.com/[a-zA-Z0-9_.-]+/[a-zA-Z0-9_.-]+(\.git)?$ ]] || { echo 'Expected a GitHub repository URL without tokens.'; exit 1; }
read -r -p 'Release tag or full commit SHA: ' bamdad_ref </dev/tty
[[ "$bamdad_ref" =~ ^[a-zA-Z0-9][a-zA-Z0-9._/-]*$ && "$bamdad_ref" != *..* ]] || { echo 'Invalid release reference'; exit 1; }
read -r -s -p 'GitHub read-only token for a private repository (blank = existing Git authentication): ' BAMDAD_INSTALL_GITHUB_TOKEN </dev/tty
printf '\n'
apt-get update
apt-get install -y ca-certificates curl git dnsutils
if ! getent ahosts "$bamdad_domain" >/dev/null; then echo 'DNS name does not resolve; create its A/AAAA records first.'; exit 1; fi
printf 'Current DNS addresses:\n'
getent ahosts "$bamdad_domain"
printf 'These records must point to this host; public inbound TCP 80 and 443 must reach it.\n'
read -r -p 'DNS and inbound ports are ready? [yes/no]: ' bamdad_ready </dev/tty
[[ "$bamdad_ready" == yes ]] || { echo 'No application installed. Correct DNS/firewall and rerun.'; exit 1; }
if ! command -v docker >/dev/null; then
  for bamdad_package in docker.io docker-compose docker-compose-v2 podman-docker containerd runc; do
    if dpkg-query -W -f='${Status}' "$bamdad_package" 2>/dev/null | grep -q 'install ok installed'; then
      echo "Conflicting package $bamdad_package is installed. Review its workloads before removing it; installer will not remove it."; exit 1
    fi
  done
  install -m 0755 -d /etc/apt/keyrings
  curl --proto '=https' --tlsv1.2 -fsSL https://download.docker.com/linux/ubuntu/gpg -o /etc/apt/keyrings/docker.asc
  chmod a+r /etc/apt/keyrings/docker.asc
  cat > /etc/apt/sources.list.d/docker.sources <<EOF
Types: deb
URIs: https://download.docker.com/linux/ubuntu
Suites: ${VERSION_CODENAME}
Components: stable
Architectures: $(dpkg --print-architecture)
Signed-By: /etc/apt/keyrings/docker.asc
EOF
  apt-get update
  apt-get install -y docker-ce docker-ce-cli containerd.io docker-buildx-plugin docker-compose-plugin
fi
docker compose version >/dev/null || { echo 'Existing Docker lacks Compose v2. Install its matching Compose plugin before retrying.'; exit 1; }
systemctl enable --now docker
install -d -m 0755 /opt/bamdaddesk-control
if [[ -n "$BAMDAD_INSTALL_GITHUB_TOKEN" ]]; then
  export BAMDAD_INSTALL_GITHUB_TOKEN
  bamdad_askpass=$(mktemp /tmp/bamdad-git-askpass.XXXXXX)
  trap 'rm -f -- "$bamdad_askpass"; unset BAMDAD_INSTALL_GITHUB_TOKEN' EXIT
  cat > "$bamdad_askpass" <<'ASKPASS'
#!/usr/bin/env bash
case "$1" in
  *Username*) printf '%s\n' x-access-token ;;
  *) printf '%s\n' "$BAMDAD_INSTALL_GITHUB_TOKEN" ;;
esac
ASKPASS
  chmod 700 "$bamdad_askpass"
  git -c credential.helper= -c core.askPass="$bamdad_askpass" clone --filter=blob:none --no-checkout "$bamdad_repo" "$bamdad_source"
  git -c credential.helper= -c core.askPass="$bamdad_askpass" -C "$bamdad_source" fetch origin "$bamdad_ref"
  rm -f -- "$bamdad_askpass"
  unset BAMDAD_INSTALL_GITHUB_TOKEN
  trap - EXIT
else
  git clone --filter=blob:none --no-checkout "$bamdad_repo" "$bamdad_source"
  git -C "$bamdad_source" fetch origin "$bamdad_ref"
fi
git -C "$bamdad_source" checkout --detach FETCH_HEAD
cd "$bamdad_source/bamdad-control"
[[ -f compose.yaml && -f requirements.lock ]] || { echo 'Release does not contain the control panel.'; exit 1; }
install -d -m 0700 -o 10001 -g 10001 "$bamdad_data"
printf 'BAMDAD_DOMAIN=%s\nBAMDAD_TLS_EMAIL=%s\nBAMDAD_DATA_DIR=%s\n' "$bamdad_domain" "$bamdad_email" "$bamdad_data" > .env
docker compose config --quiet
docker compose build --pull
docker compose run --rm api python -m control.bootstrap </dev/tty
docker compose up -d --wait --wait-timeout 180
printf '\nPanel: https://%s\nData: %s\nSource commit: ' "$bamdad_domain" "$bamdad_data"
git rev-parse HEAD
printf 'Check HTTPS: curl --fail https://%s/healthz\nUse the web panel to create enrollment tokens and set ID/relay server policies.\n' "$bamdad_domain"
