#!/bin/sh
set -eu

# This is the published-image installer. The source checkout uses ../install.sh.
asset_url=https://sinlu.app/sensor
release_image=ghcr.io/sinlu-app/sinlu-sensor:1.0.0@sha256:6dea728f1ebacf9989c6b244f6252d58af876d2d2f5ad5076cd1f5e0bb7aae60
install_dir=${SINLU_INSTALL_DIR:-"$HOME/sinlu-sensor"}

# Progress reads as a short checklist. On a terminal each step shows a spinner
# until it finishes; otherwise each step prints a plain line. What Docker, apt
# and the other tools print goes to a log that keeps only the latest step and
# is shown only if that step fails.
live=0
if [ -t 2 ] && [ "${TERM:-dumb}" != dumb ]; then live=1; fi
bold=; dim=; green=; reset=
if [ "$live" = 1 ] && [ -t 1 ] && [ -z "${NO_COLOR:-}" ]; then
    bold=$(printf '\033[1m'); dim=$(printf '\033[2m'); green=$(printf '\033[32m'); reset=$(printf '\033[0m')
fi
spinner=
log=/dev/null
docker_checked=0

say() { printf '%s\n' "$*" >&2; }
check() { printf '  %s✓%s %s\n' "$green" "$reset" "$*" >&2; }
note() { printf '    %s%s%s\n' "$dim" "$*" "$reset" >&2; }
fail() {
    printf '\n%sCouldn’t finish setting up Sinlú Sensor.%s\n%s\n' "$bold" "$reset" "$*" >&2
    exit 1
}
show_log() {
    [ -s "$log" ] || return 0
    note 'Details:'
    tail -n 12 "$log" | LC_ALL=C tr -d '\000-\010\013-\037\177' | sed 's/^/      /' >&2
}
spin() {
    frame=0
    while :; do
        case $frame in
            0) mark='⠋' ;; 1) mark='⠙' ;; 2) mark='⠹' ;; 3) mark='⠸' ;; 4) mark='⠼' ;;
            5) mark='⠴' ;; 6) mark='⠦' ;; 7) mark='⠧' ;; 8) mark='⠇' ;; *) mark='⠏' ;;
        esac
        printf '\r  %s %s…' "$mark" "$1" >&2
        frame=$(( (frame + 1) % 10 ))
        sleep 0.1 2>/dev/null || sleep 1
    done
}
stop_spinner() {
    [ -n "$spinner" ] || return 0
    kill "$spinner" 2>/dev/null || :
    wait "$spinner" 2>/dev/null || :
    spinner=
    printf '\r\033[K\033[?25h' >&2
}
# step LABEL command...: runs the command with its output in the log, shows
# LABEL while it works, and leaves the command's exit status in $status.
# Run the operation in the foreground so Ctrl-C can interrupt it. The spinner
# runs independently and is restored by cleanup if the installer exits early.
# Call step and run as plain statements, never inside if, && or ||, so set -e
# still applies inside the command.
step() {
    label=$1; shift
    if [ "$live" = 1 ]; then
        printf '\033[?25l' >&2
        spin "$label" &
        spinner=$!
    else
        say "  … $label"
    fi
    set +e
    ( set -e; "$@" ) </dev/null >"$log" 2>&1
    status=$?
    set -e
    stop_spinner
}
# run LABEL DONE PROBLEM command...: a step that shows DONE when it works, or
# the log and PROBLEM, and stops the install, when it doesn't.
run() {
    label=$1; finished=$2; problem=$3; shift 3
    step "$label" "$@"
    if [ "$status" = 0 ]; then
        check "$finished"
        return 0
    fi
    printf '  ✗ %s\n' "$label" >&2
    show_log
    fail "$problem"
}
as_root() {
    if [ "$(id -u)" = 0 ]; then
        "$@"
    else
        command -v sudo >/dev/null 2>&1 || fail 'Setting up Docker needs administrator access. Install sudo or run this as root, then run the install command again.'
        sudo -n "$@"
    fi
}

system=$(uname -s)
machine=$(uname -m)
case "$system" in Darwin) this='this Mac'; This='This Mac' ;; *) this='this computer'; This='This computer' ;; esac

# Sinlú in block letters with the accent on the U, then SENSOR under it, in the
# brand orange (#FF9E24) shading from its soft tint at the top to a deeper one.
banner() {
    if [ -z "$bold" ]; then
        set -- '' '' '' '' '' '' ''
    else
        case "${COLORTERM:-}:${TERM:-}" in
            truecolor:*|24bit:*) set -- '38;2;255;184;97' '38;2;255;176;78' '38;2;255;167;59' \
                '38;2;255;158;36' '38;2;251;150;32' '38;2;247;142;26' '38;2;242;138;18' ;;
            *256color*) set -- '38;5;215' '38;5;215' '38;5;214' '38;5;214' '38;5;214' '38;5;208' '38;5;208' ;;
            *) set -- 33 33 33 33 33 33 33 ;;
        esac
    fi
    say ''
    for art in \
        '                          __' \
        '                         /_/' \
        '   ____ ___ _   _ _    _   _' \
        '  / ___|_ _| \ | | |  | | | |' \
        '  \___ \| ||  \| | |  | | | |' \
        '   ___) | || |\  | |__| |_| |' \
        '  |____/___|_| \_|_____\___/'
    do
        if [ -n "$1" ]; then printf '\033[%sm%s\033[0m\n' "$1" "$art" >&2; else say "$art"; fi
        shift
        sleep 0.03 2>/dev/null || :
    done
    say "                  ${bold}S E N S O R${reset}"
    say ''
}

if [ "$live" = 1 ]; then
    banner
else
    say ''
    say "${bold}Sinlú Sensor${reset}"
fi
say "${dim}Setting it up on $this.${reset}"
say ''

case "$system:$machine" in
    Linux:aarch64|Linux:x86_64) compose_file=compose.yaml ;;
    Darwin:arm64|Darwin:x86_64) compose_file=compose.macos.yaml ;;
    *) fail 'This installer works on macOS and 64-bit Linux.' ;;
esac

case "${DOCKER_HOST:-}" in
    ''|unix://*) ;;
    *) fail 'DOCKER_HOST points Docker at another computer. Unset it, then run the install command again.' ;;
esac

scratch=$(mktemp -d)
log=$scratch/install.log
: > "$log"
pending=
desktop_volume=
cleanup() {
    stop_spinner
    if [ -n "$pending" ]; then rm -f -- "$pending"; fi
    if [ -n "$desktop_volume" ]; then
        hdiutil detach "$desktop_volume" -quiet || return
    fi
    rm -rf -- "$scratch"
}
trap cleanup EXIT
trap 'exit 1' HUP INT TERM
check "$This can run Sinlú Sensor"

fetch() {
    set -- --fail --location --show-error --proto '=https' --proto-redir '=https' --retry 2 "$@"
    curl --silent "$@"
}

check_linux_release() {
    . /etc/os-release
    case "${ID:-}" in
        debian|raspbian) family=debian; suite=${VERSION_CODENAME:-} ;;
        ubuntu) family=ubuntu; suite=${UBUNTU_CODENAME:-${VERSION_CODENAME:-}} ;;
        *) fail 'Docker can be added for you on Debian, Ubuntu and Raspberry Pi OS (64-bit). Install Docker yourself, then run the install command again.' ;;
    esac
    case "$suite" in ''|*[!a-z0-9-]*) fail 'Couldn’t tell which Linux release this is. Install Docker yourself, then run the install command again.' ;; esac
    architecture=$(dpkg --print-architecture)
    case "$architecture" in amd64|arm64) ;; *) fail 'Docker needs a 64-bit system (amd64 or arm64).' ;; esac
}

install_linux_docker() {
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

# Asks for the password up front, so no prompt appears under a spinner.
ask_for_password() {
    [ "$(id -u)" != 0 ] || return 0
    command -v sudo >/dev/null 2>&1 || fail 'Setting up Docker needs administrator access. Install sudo or run this as root, then run the install command again.'
    sudo -n true 2>/dev/null && return 0
    note "$1"
    sudo -v || fail 'The password wasn’t accepted. Run the install command again to retry.'
}

local_docker() {
    context=$("$@" context show) || return 1
    endpoint=$("$@" context inspect "$context" --format '{{.Endpoints.docker.Host}}') || return 1
    case "$endpoint" in unix://*) return 0 ;; esac
    return 1
}

docker_ready() {
    docker compose version >/dev/null 2>&1 && docker info >/dev/null 2>&1
}

wait_for_docker() {
    attempts=0
    until local_docker docker 2>/dev/null && docker_ready; do
        attempts=$((attempts + 1))
        [ "$attempts" -lt 90 ] || return 1
        sleep 2
    done
}

verify_docker_desktop() {
    docker_signer='anchor apple generic and identifier "com.docker.docker" and certificate leaf[subject.OU] = "9BNSXJN65R"'
    codesign --verify --deep --strict --requirement "$docker_signer" "$1"
}

install_docker_desktop() {
    architecture=amd64
    if [ "$machine" = arm64 ] || [ "$(sysctl -in hw.optional.arm64 2>/dev/null)" = 1 ]; then
        architecture=arm64
    fi
    note 'Sinlú Sensor runs inside Docker Desktop, which needs to be installed on this Mac.'
    say '  Downloading Docker Desktop (a large download, it can take a few minutes)…'
    if [ "$live" = 1 ]; then
        curl --progress-bar --fail --location --show-error --proto '=https' --proto-redir '=https' --retry 2 \
            "https://desktop.docker.com/mac/main/$architecture/Docker.dmg" -o "$scratch/Docker.dmg" \
            || fail 'Docker Desktop couldn’t be downloaded. Check the internet connection, then run the install command again.'
    else
        fetch "https://desktop.docker.com/mac/main/$architecture/Docker.dmg" -o "$scratch/Docker.dmg" \
            || fail 'Docker Desktop couldn’t be downloaded. Check the internet connection, then run the install command again.'
    fi
    check 'Docker Desktop downloaded'
    mkdir "$scratch/docker-volume"
    hdiutil attach "$scratch/Docker.dmg" -readonly -nobrowse -mountpoint "$scratch/docker-volume" -quiet 2>"$log" \
        || { show_log; fail 'The Docker Desktop disk image couldn’t be opened. Run the install command again.'; }
    desktop_volume=$scratch/docker-volume
    docker_bundle=$desktop_volume/Docker.app
    run 'Making sure the download really comes from Docker' 'The download is genuine' \
        'The Docker Desktop download isn’t signed by Docker, so it wasn’t installed. Run the install command again to download it again.' \
        verify_docker_desktop "$docker_bundle"
    ask_for_password 'Installing Docker Desktop needs your Mac password.'
    run 'Installing Docker Desktop' 'Docker Desktop installed' \
        'Docker Desktop couldn’t be installed. Install it from docker.com, then run the install command again.' \
        as_root "$docker_bundle/Contents/MacOS/install"
    hdiutil detach "$desktop_volume" -quiet
    desktop_volume=
}

prepare_macos_docker() {
    desktop_app=/Applications/Docker.app
    if [ -d "$HOME/Applications/Docker.app" ] && [ ! -d "$desktop_app" ]; then
        desktop_app=$HOME/Applications/Docker.app
    fi
    PATH=$PATH:$HOME/.docker/bin:$desktop_app/Contents/Resources/bin
    export PATH
    if command -v docker >/dev/null 2>&1; then
        local_docker docker || fail 'Docker is set to use another computer. Run “docker context use default”, then run the install command again.'
        if docker_ready; then return; fi
    fi
    if [ ! -d "$desktop_app" ]; then install_docker_desktop; fi
    note 'Opening Docker Desktop. If it shows setup screens, go through them, then come back here.'
    open -a "$desktop_app"
    run 'Waiting for Docker Desktop to start' 'Docker is running' \
        'Docker Desktop didn’t finish starting. Open it, wait until it says it’s running, then run the install command again.' \
        wait_for_docker
    docker_checked=1
}

if [ "$system" = Darwin ]; then
    prepare_macos_docker
elif ! command -v docker >/dev/null 2>&1; then
    check_linux_release
    note 'Sinlú Sensor runs inside Docker. It isn’t on this computer yet, so it’s being added.'
    ask_for_password 'Installing Docker needs your password.'
    run 'Installing Docker, which can take a few minutes' 'Docker installed' \
        'Docker couldn’t be installed. Check the internet connection, then run the install command again.' \
        install_linux_docker docker-ce docker-ce-cli containerd.io docker-buildx-plugin docker-compose-plugin
elif ! docker compose version >/dev/null 2>&1; then
    check_linux_release
    note 'Docker is here but is missing its Compose add-on, so it’s being added.'
    ask_for_password 'Adding it needs your password.'
    run 'Adding Docker Compose' 'Docker Compose added' \
        'Docker Compose couldn’t be added. Check the internet connection, then run the install command again.' \
        install_linux_docker docker-compose-plugin
fi

local_docker docker || fail 'Docker is set to use another computer. Run “docker context use default”, then run the install command again.'
use_root=0
if ! docker info >/dev/null 2>&1; then
    [ "$system" = Linux ] || fail 'Docker isn’t running. Start Docker Desktop, then run the install command again.'
    ask_for_password 'Docker on this computer needs your password.'
    local_docker as_root docker || fail 'Docker is set to use another computer. Run “sudo docker context use default”, then run the install command again.'
    as_root docker info >/dev/null 2>"$log" || fail 'Docker isn’t running. Start it with “sudo systemctl start docker”, then run the install command again.'
    use_root=1
fi
[ "$docker_checked" = 1 ] || check 'Docker is running'
docker_cli() {
    if [ "$use_root" = 1 ]; then
        as_root env COMPOSE_ANSI=never COMPOSE_PROGRESS=plain docker "$@"
    else
        COMPOSE_ANSI=never COMPOSE_PROGRESS=plain docker "$@"
    fi
}

mkdir -p "$install_dir"
cd "$install_dir"
case "$PWD" in
    "$HOME"/*) shown_dir="~${PWD#"$HOME"}" ;;
    *) shown_dir=$PWD ;;
esac
ups_overlay=
compose() {
    if [ -n "$ups_overlay" ]; then
        docker_cli compose -f "$compose_file" -f "$ups_overlay" "$@"
    else
        docker_cli compose -f "$compose_file" "$@"
    fi
}

is_stock_compose_for_upgrade() {
    [ -f "$compose_file" ] && [ ! -L "$compose_file" ] || return 1
    case "$system" in
        Darwin) checksum=$(shasum -a 256 < "$compose_file") || return 1 ;;
        Linux) checksum=$(sha256sum < "$compose_file") || return 1 ;;
    esac
    case "$system:${checksum%% *}" in
        Darwin:65f40dee4b8dbfb3200ae8f44dfbc0a0bb4cbbf904e908c60affe63d341c5bf7|\
        Darwin:2b1f83579e3a955cdd89f95c06aa119810ae0e1d20ad422402e5027f443d8cf8|\
        Linux:08898e2e687925951e373cf33d81ddf0b78dd25e4cb5b9b58bc1e683916d10d8|\
        Darwin:4f5f6c31b87e93a2e40f9673d6c8bcac524a2c10a72d616b7f2a8215ca7fdf98|\
        Darwin:10f2ed615e1e5f2011bae74066d50d19d18a174e9247545f855b38a20b0eb4d7|\
        Linux:832e7ea1c4a58cf43c17701569b2eb5741f9af66999c627cde52cbb8a1d90d65|\
        Darwin:ab4de414301141a9deb18014c16507ba47827736bee7d0abaccf0768a1bc3214|\
        Linux:dc27c855c4038ce96035b6d12c43fd5984b6daf0d21c3dc295a94460efa8c271|\
        Darwin:51a28d3f3bf122b67f66d0bbc614295faa206444e710ea33b6e3eb508c404a27|\
        Linux:669e32b146489a663773651b25a4677d1a8c84447add51976fd836101e66cbfa|\
        Darwin:27f9880e4c540fe3797d09162a77d4d003300e4f60424d273feabd5d10b067a2|\
        Linux:97f623a965d44c858fb5e2f7e2d7e61334be3d8a69fd7ed824b38a2954ce75ef) return 0 ;;
        *) return 1 ;;
    esac
}

# The page opens on this computer's network address, on a Mac the same as on
# Linux (owner, 2026-12-04: an old laptop set aside is a sensor like a Pi,
# opened from a phone, over a VPN or Tailscale). Without one, a Mac falls back
# to its .local name, as the runtime does with Linux's hostname.
if [ ! -e .env ]; then
    host=${SINLU_DASHBOARD_HOST:-}
    if [ -z "$host" ] && [ "$system" = Linux ] && command -v ip >/dev/null 2>&1; then
        host=$(ip -4 route get 1.1.1.1 2>/dev/null | awk '{for(i=1;i<NF;i++) if ($i=="src") {print $(i+1); exit}}')
    fi
    if [ -z "$host" ] && [ "$system" = Darwin ]; then
        interface=$(route -n get default 2>/dev/null | awk '$1 == "interface:" {print $2; exit}')
        if [ -n "$interface" ]; then
            host=$(ipconfig getifaddr "$interface" 2>/dev/null) || host=
        fi
        if [ -z "$host" ]; then
            host=$(scutil --get LocalHostName 2>/dev/null) || host=
            [ -z "$host" ] || host=$host.local
        fi
    fi
    case "$host" in
        '') ;;
        *[!a-zA-Z0-9.:-]*) fail 'Use a hostname or IP address for SINLU_DASHBOARD_HOST.' ;;
        *) (umask 077; set -C; printf 'SINLU_DASHBOARD_HOST=%s\n' "$host" > .env) ;;
    esac
fi

upgrade_stock_compose=0
downloaded_config=0
if is_stock_compose_for_upgrade; then
    upgrade_stock_compose=1
fi

if [ ! -e "$compose_file" ] || [ "$upgrade_stock_compose" = 1 ]; then
    command -v curl >/dev/null 2>&1 || fail 'This needs curl. Install it, then run the install command again.'
    pending=$(mktemp .compose.XXXXXX)
    fetch "$asset_url/$compose_file" -o "$pending" 2>"$log" \
        || { show_log; fail 'Sinlú Sensor’s setup file couldn’t be downloaded. Check the internet connection, then run the install command again.'; }
    docker_cli compose -f "$pending" config --quiet 2>"$log" \
        || { show_log; fail 'Sinlú Sensor’s setup file didn’t check out. Run the install command again.'; }
    downloaded_image=$(docker_cli compose -f "$pending" config --images 2>"$log") \
        || { show_log; fail 'Sinlú Sensor’s setup file didn’t identify its release image.'; }
    [ "$downloaded_image" = "$release_image" ] \
        || fail 'The setup file points to a different Sinlú Sensor release. Run the install command again.'
    if [ "$upgrade_stock_compose" = 1 ]; then
        is_stock_compose_for_upgrade || fail 'Your saved setup changed while this was running. Run the install command again.'
        mv -f "$pending" "$compose_file"
    elif [ "$system" = Darwin ]; then
        [ ! -d "$compose_file" ] || fail "$shown_dir/$compose_file is a folder. Move it aside, then run the install command again."
        ln -h "$pending" "$compose_file"
    else
        ln -T -- "$pending" "$compose_file"
    fi
    rm -f -- "$pending"
    pending=
    downloaded_config=1
    if [ "$upgrade_stock_compose" = 1 ]; then
        check "Updated your earlier setup in $shown_dir"
    else
        check "Sinlú Sensor’s files are in $shown_dir"
    fi
else
    check "Found your earlier setup in $shown_dir"
fi

if [ "$downloaded_config" = 1 ]; then
    image=$(compose config --images 2>/dev/null | head -n 1)
    if [ -n "$image" ] && ! docker_cli image inspect "$image" >/dev/null 2>&1; then
        run 'Downloading Sinlú Sensor' 'Sinlú Sensor downloaded' \
            'Sinlú Sensor couldn’t be downloaded. Check the internet connection, then run the install command again.' \
            compose pull --quiet sensor
    fi
fi
run 'Starting Sinlú Sensor' 'Sinlú Sensor is running' \
    'Sinlú Sensor didn’t start. Run the install command again; if it happens again, restart Docker first.' \
    compose up -d --wait --wait-timeout 120
# A UPS plugged in by USB is read on this computer, outside Docker, by a small
# helper that comes inside the image. It is one line of the checklist like any
# other step: what it prints (apt and systemd, on Linux) goes to the log, and a
# password it needs is asked for before its spinner starts. It is optional:
# when the helper can't be set up, Sinlú Sensor runs without it.
usb_ups_fits() {
    # The systems the helper itself accepts; on any other it isn't tried.
    case "$system" in
        Darwin) return 0 ;;
        Linux)
            case "$(uname -r)" in *[Mm]icrosoft*|*[Ll]inuxkit*) return 1 ;; esac
            [ -d /run/systemd/system ] && command -v systemctl >/dev/null 2>&1 ;;
        *) return 1 ;;
    esac
}
usb_ups_password() {
    [ "$system" = Linux ] && [ "$(id -u)" != 0 ] || return 0
    command -v sudo >/dev/null 2>&1 || return 1
    sudo -n true 2>/dev/null && return 0
    ( exec </dev/tty ) 2>/dev/null || return 1
    note 'Getting ready for a UPS plugged in by USB needs your password.'
    sudo -v
}
# Sets up the helper, then restarts Sinlú Sensor with its readings attached.
# The ready file tells a failed helper (optional) from a failed restart.
prepare_usb_ups() {
    rm -rf -- "$scratch/ups"
    mkdir "$scratch/ups"
    for asset in ups_install.sh ups_linux.py ups_macos.js; do
        compose exec -T sensor cat "/app/sinlu_sensor/$asset" > "$scratch/ups/$asset"
    done
    sh "$scratch/ups/ups_install.sh" "$scratch/ups/compose.yaml"
    install -m 0644 "$scratch/ups/compose.yaml" compose.usb-ups.yaml
    : > "$scratch/ups/ready"
    ups_overlay=compose.usb-ups.yaml
    compose up -d --wait --wait-timeout 120
}

image=$(compose config --images 2>/dev/null | head -n 1)
case "$image" in
    ghcr.io/sinlu-app/sinlu-sensor:*|ghcr.io/sinlu-app/sinlu-sensor@sha256:*)
        if [ "${SINLU_ENABLE_USB_UPS:-1}" = 1 ] && usb_ups_fits &&
            compose exec -T sensor test -f /app/sinlu_sensor/ups_install.sh </dev/null >/dev/null 2>&1; then
            status=1
            if usb_ups_password; then
                step 'Getting ready for a UPS plugged in by USB' prepare_usb_ups
            fi
            if [ "$status" = 0 ]; then
                ups_overlay=compose.usb-ups.yaml
                check 'Ready for a UPS plugged in by USB'
            elif [ -e "$scratch/ups/ready" ]; then
                printf '  ✗ %s\n' "$label" >&2
                show_log
                fail 'Sinlú Sensor didn’t start again with the UPS connection. Run the install command again; if it happens again, restart Docker first.'
            else
                printf '  %s–%s Not ready for a UPS plugged in by USB\n' "$dim" "$reset" >&2
                note 'Sinlú Sensor works without it. Run the install command again to try once more.'
            fi
        fi
        ;;
esac

dashboard=$(compose exec -T sensor python3 -m sinlu_sensor open </dev/null 2>"$log") \
    || { show_log; fail 'Sinlú Sensor is running but didn’t share its address. Run the install command again.'; }

compose exec -T sensor python3 -m sinlu_sensor dashboard-ca </dev/null > "$scratch/sinlu-sensor-ca.cer" 2>"$log" \
    || { show_log; fail 'Sinlú Sensor is running but didn’t make its certificate. Run the install command again.'; }
install -m 0644 "$scratch/sinlu-sensor-ca.cer" sinlu-sensor-ca.cer
# The page asks for a username and password the first time it opens (owner,
# 2026-12-04), so a fresh install ends with just where to open it. A later run
# says who signs in and can clear it, which is also the way back in after a
# forgotten password.
legacy_code=
if ! username=$(compose exec -T sensor python3 -m sinlu_sensor dashboard-account --show </dev/null 2>"$log"); then
    if [ "$image" = "$release_image" ] ||
        ! legacy_code=$(compose exec -T sensor python3 -m sinlu_sensor dashboard-code </dev/null 2>"$log"); then
        show_log
        fail 'Sinlú Sensor is running but didn’t answer about its sign-in. Run the install command again.'
    fi
fi

if [ -n "$username" ] && ( exec </dev/tty ) 2>/dev/null; then
    printf '\n  You sign in to Sinlú Sensor as %s%s%s.\n' "$bold" "$username" "$reset" >&2
    printf '  Change the username or password? [y/N] ' >&2
    read -r answer </dev/tty || answer=
    case $answer in
        [Yy]*)
            compose exec -T sensor python3 -m sinlu_sensor dashboard-account --reset </dev/null >/dev/null 2>"$log" \
                || { show_log; fail 'Sinlú Sensor is running but couldn’t clear its sign-in. Run the install command again.'; }
            username= ;;
    esac
fi

if [ -n "$username" ]; then
    printf '\n%sAll set!%s To open Sinlú Sensor, use your phone on the same Wi-Fi:\n\n' "$bold" "$reset"
else
    printf '\n%sAll set!%s To finish setting up Sinlú Sensor, use your phone on the same Wi-Fi:\n\n' "$bold" "$reset"
fi
printf '  1. The first time, copy this file to your phone and trust it:\n'
printf '     %s\n' "$PWD/sinlu-sensor-ca.cer"
printf '  2. Open %s%s%s\n' "$bold" "$dashboard" "$reset"
if [ -n "$username" ]; then
    printf '  3. Sign in as %s%s%s.\n\n' "$bold" "$username" "$reset"
elif [ -n "$legacy_code" ]; then
    printf '  3. Sign in with this code: %s%s%s\n' "$bold" "$legacy_code" "$reset"
    printf '     %sIt works for five minutes. Run the install command again for a new one.%s\n\n' "$dim" "$reset"
else
    printf '  3. Create a username and password there.\n\n'
fi
