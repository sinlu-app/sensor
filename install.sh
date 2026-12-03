#!/bin/sh
set -eu

# This is the published-image installer. The source checkout uses ../install.sh.
asset_url=https://sinlu.app/sensor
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
# Run the operation in the foreground so Ctrl-C can interrupt it. The spinner
# runs independently and is restored by cleanup if the installer exits early.
run() {
    label=$1; finished=$2; problem=$3; shift 3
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
    note 'Opening Docker Desktop. Complete its first-run setup if prompted, then come back here.'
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
compose() { docker_cli compose -f "$compose_file" "$@"; }

is_original_macos_compose() {
    # Replace only the stock config from the first Mac release.
    [ -f "$compose_file" ] && [ ! -L "$compose_file" ] || return 1
    checksum=$(shasum -a 256 < "$compose_file") || return 1
    [ "${checksum%% *}" = 65f40dee4b8dbfb3200ae8f44dfbc0a0bb4cbbf904e908c60affe63d341c5bf7 ]
}

if [ "$system" = Linux ] && [ ! -e .env ]; then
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

update_macos_port=0
downloaded_config=0
if [ "$system" = Darwin ] && is_original_macos_compose; then
    update_macos_port=1
fi

if [ ! -e "$compose_file" ] || [ "$update_macos_port" = 1 ]; then
    command -v curl >/dev/null 2>&1 || fail 'This needs curl. Install it, then run the install command again.'
    pending=$(mktemp .compose.XXXXXX)
    fetch "$asset_url/$compose_file" -o "$pending" 2>"$log" \
        || { show_log; fail 'Sinlú Sensor’s setup file couldn’t be downloaded. Check the internet connection, then run the install command again.'; }
    docker_cli compose -f "$pending" config --quiet 2>"$log" \
        || { show_log; fail 'Sinlú Sensor’s setup file didn’t check out. Run the install command again.'; }
    if [ "$update_macos_port" = 1 ]; then
        is_original_macos_compose || fail 'Your saved setup changed while this was running. Run the install command again.'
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
    if [ "$update_macos_port" = 1 ]; then
        check "Updated your earlier setup in $shown_dir"
        note 'Its setup page moves to a new address, shown at the end.'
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
dashboard=$(compose exec -T sensor python3 -m sinlu_sensor open </dev/null 2>"$log") \
    || { show_log; fail 'Sinlú Sensor is running but didn’t share its address. Run the install command again.'; }

if [ "$system" = Darwin ]; then
    printf '\n%sAll set!%s To finish setting up Sinlú Sensor, open this page on this Mac:\n\n' "$bold" "$reset"
    printf '    %s%s%s\n\n' "$bold" "$dashboard" "$reset"
    exit 0
fi

compose exec -T sensor python3 -m sinlu_sensor dashboard-ca </dev/null > "$scratch/sinlu-sensor-ca.cer" 2>"$log" \
    || { show_log; fail 'Sinlú Sensor is running but didn’t make its certificate. Run the install command again.'; }
install -m 0644 "$scratch/sinlu-sensor-ca.cer" sinlu-sensor-ca.cer
code=$(compose exec -T sensor python3 -m sinlu_sensor dashboard-code </dev/null 2>"$log") \
    || { show_log; fail 'Sinlú Sensor is running but didn’t give a sign-in code. Run the install command again.'; }

printf '\n%sAll set!%s To finish setting up Sinlú Sensor, use your phone on the same Wi-Fi:\n\n' "$bold" "$reset"
printf '  1. The first time, copy this file to your phone and trust it:\n'
printf '     %s\n' "$PWD/sinlu-sensor-ca.cer"
printf '  2. Open %s%s%s\n' "$bold" "$dashboard" "$reset"
printf '  3. Sign in with this code: %s%s%s\n' "$bold" "$code" "$reset"
printf '     %sIt works for five minutes. Run the install command again for a new one.%s\n\n' "$dim" "$reset"
