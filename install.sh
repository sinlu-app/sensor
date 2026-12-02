#!/bin/sh
set -eu

# This is the published-image installer. The source checkout uses ../install.sh.
compose_url=https://sinlu.app/sensor/compose.yaml
install_dir=${SINLU_INSTALL_DIR:-"$HOME/sinlu-sensor"}

fail() { printf '%s\n' "$*" >&2; exit 1; }
as_root() {
    if [ "$(id -u)" = 0 ]; then
        "$@"
    else
        command -v sudo >/dev/null 2>&1 || fail 'Run this installer as root or install sudo to enable Docker setup.'
        sudo "$@"
    fi
}

case "$(uname -s):$(uname -m)" in
    Linux:aarch64|Linux:x86_64) ;;
    *) fail 'This installer requires a 64-bit Linux host. Use the Home Assistant app for Home Assistant OS.' ;;
esac

case "${DOCKER_HOST:-}" in
    ''|unix://*) ;;
    *) fail 'Use a local Docker Engine to install Sinlú Sensor.' ;;
esac

scratch=$(mktemp -d)
pending=
trap 'if [ -n "$pending" ]; then rm -f -- "$pending"; fi; rm -rf -- "$scratch"' EXIT
trap 'exit 1' HUP INT TERM
fetch() { curl -fsSL --proto '=https' --proto-redir '=https' --retry 2 "$@"; }

install_docker() {
    . /etc/os-release
    case "${ID:-}" in
        debian|raspbian) family=debian; suite=${VERSION_CODENAME:-} ;;
        ubuntu) family=ubuntu; suite=${UBUNTU_CODENAME:-${VERSION_CODENAME:-}} ;;
        *) fail 'Automatic Docker installation supports Debian, Ubuntu and Raspberry Pi OS 64-bit.' ;;
    esac
    case "$suite" in ''|*[!a-z0-9-]*) fail 'Could not determine the Linux release codename.' ;; esac
    architecture=$(dpkg --print-architecture)
    case "$architecture" in amd64|arm64) ;; *) fail 'Docker packages require amd64 or arm64.' ;; esac

    as_root apt-get update
    if ! apt-cache policy | grep -qF "https://download.docker.com/linux/$family"; then
        as_root apt-get install -y --no-remove ca-certificates curl
        fetch "https://download.docker.com/linux/$family/gpg" -o "$scratch/docker.asc"
        as_root install -d -m 0755 /etc/apt/keyrings /etc/apt/sources.list.d
        as_root install -m 0644 "$scratch/docker.asc" /etc/apt/keyrings/sinlu-docker.asc
        cat > "$scratch/docker.sources" <<EOF
Types: deb
URIs: https://download.docker.com/linux/$family
Suites: $suite
Components: stable
Architectures: $architecture
Signed-By: /etc/apt/keyrings/sinlu-docker.asc
EOF
        as_root install -m 0644 "$scratch/docker.sources" /etc/apt/sources.list.d/sinlu-docker.sources
        as_root apt-get update
    fi
    as_root env DEBIAN_FRONTEND=noninteractive apt-get install -y --no-remove "$@"
}

if ! command -v docker >/dev/null 2>&1; then
    install_docker docker-ce docker-ce-cli containerd.io docker-buildx-plugin docker-compose-plugin
elif ! docker compose version >/dev/null 2>&1; then
    install_docker docker-compose-plugin
fi

local_docker() {
    context=$("$@" context show) || return 1
    endpoint=$("$@" context inspect "$context" --format '{{.Endpoints.docker.Host}}') || return 1
    case "$endpoint" in unix://*) return 0 ;; esac
    return 1
}

local_docker docker || fail 'Use a local Docker Engine to install Sinlú Sensor.'
use_root=0
if ! docker info >/dev/null 2>&1; then
    local_docker as_root docker || fail 'Use a local Docker Engine to install Sinlú Sensor.'
    as_root docker info >/dev/null || fail 'Start the local Docker Engine and run the installer again.'
    use_root=1
fi
docker_cli() {
    if [ "$use_root" = 1 ]; then as_root docker "$@"; else docker "$@"; fi
}

mkdir -p "$install_dir"
cd "$install_dir"
compose() { docker_cli compose -f compose.yaml "$@"; }

if [ ! -e .env ]; then
    host=${SINLU_DASHBOARD_HOST:-}
    if [ -z "$host" ] && command -v ip >/dev/null 2>&1; then
        host=$(ip -4 route get 1.1.1.1 2>/dev/null | awk '{for(i=1;i<NF;i++) if ($i=="src") {print $(i+1); exit}}')
    fi
    case "$host" in
        '') ;;
        *[!a-zA-Z0-9.:-]*) fail 'Use a hostname or IP address for SINLU_DASHBOARD_HOST.' ;;
        *) (umask 077; set -C; printf 'SINLU_DASHBOARD_HOST=%s\n' "$host" > .env) ;;
    esac
fi

if [ ! -e compose.yaml ]; then
    command -v curl >/dev/null 2>&1 || fail 'Install curl and run the installer again.'
    pending=$(mktemp .compose.XXXXXX)
    fetch "$compose_url" -o "$pending"
    docker_cli compose -f "$pending" config --quiet
    ln -T -- "$pending" compose.yaml
    rm -f -- "$pending"
    pending=
fi

compose up -d --wait --wait-timeout 120
dashboard=$(compose exec -T sensor python3 -m sinlu_sensor open </dev/null)
compose exec -T sensor python3 -m sinlu_sensor dashboard-ca </dev/null > "$scratch/sinlu-sensor-ca.cer"
install -m 0644 "$scratch/sinlu-sensor-ca.cer" sinlu-sensor-ca.cer
code=$(compose exec -T sensor python3 -m sinlu_sensor dashboard-code </dev/null)
printf '\nOpen %s from your phone on the same Wi-Fi.\n' "$dashboard"
printf 'Trust %s/sinlu-sensor-ca.cer on the phone the first time.\n' "$PWD"
printf 'Sign-in code (valid for five minutes) %s\n' "$code"
