#!/bin/sh
set -eu

# Takes Sinlú Sensor off this computer: the remove command on sinlu.app's
# Linux page and in the docs (owner, 2026-12-04: people without technical
# knowledge need an easy way to uninstall). It asks first, disconnects the
# computer from its sensor in the app, then removes Sinlú Sensor, its settings,
# its image and the helper that reads a UPS plugged in by USB. Docker (and the
# NUT packages the UPS helper may have added) stay: other things may use them.
# The sensor and its history stay in the Sinlú app.
install_dir=${SINLU_INSTALL_DIR:-"$HOME/sinlu-sensor"}

# Progress reads as the installer's short checklist (scripts/install-standalone.sh):
# a spinner per step on a terminal, a plain line otherwise, and what Docker and
# systemd print kept in a log shown only if that step fails.
live=0
if [ -t 2 ] && [ "${TERM:-dumb}" != dumb ]; then live=1; fi
bold=; dim=; green=; reset=
if [ "$live" = 1 ] && [ -t 1 ] && [ -z "${NO_COLOR:-}" ]; then
    bold=$(printf '\033[1m'); dim=$(printf '\033[2m'); green=$(printf '\033[32m'); reset=$(printf '\033[0m')
fi
spinner=
log=/dev/null

say() { printf '%s\n' "$*" >&2; }
check() { printf '  %s✓%s %s\n' "$green" "$reset" "$*" >&2; }
note() { printf '    %s%s%s\n' "$dim" "$*" "$reset" >&2; }
fail() {
    printf '\n%sCouldn’t finish removing Sinlú Sensor.%s\n%s\n' "$bold" "$reset" "$*" >&2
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
# step LABEL command...: as in the installer, leaves the exit status in $status.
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
    if [ "$(id -u)" = 0 ]; then "$@"; else sudo -n "$@"; fi
}
ask_for_password() {
    [ "$(id -u)" != 0 ] || return 0
    command -v sudo >/dev/null 2>&1 || fail 'Removing it needs administrator access. Install sudo or run this as root, then run the remove command again.'
    sudo -n true 2>/dev/null && return 0
    note "$1"
    sudo -v </dev/tty || fail 'The password wasn’t accepted. Run the remove command again to retry.'
}
# A yes or no from the person at the keyboard, even though the script itself
# arrives through a pipe.
ask() {
    printf '%s [y/N] ' "$1" >&2
    read -r answer </dev/tty || answer=
    case $answer in [Yy]*) return 0 ;; esac
    return 1
}

system=$(uname -s)
case "$system" in
    Darwin) this='this Mac'; compose_file=compose.macos.yaml; docker_name='Docker Desktop' ;;
    Linux) this='this computer'; compose_file=compose.yaml; docker_name=Docker ;;
    *) fail 'This works on macOS and Linux.' ;;
esac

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
say "${dim}Removing it from $this.${reset}"
say ''

# What is here to remove: the installed setup, the UPS helper, or both.
found=0
[ -f "$install_dir/$compose_file" ] && found=1
ups_unit=/etc/systemd/system/sinlu-sensor-ups.service
ups_agent_name=app.sinlu.sensor.usb-ups
ups_agent="$HOME/Library/LaunchAgents/$ups_agent_name.plist"
ups_support="$HOME/Library/Application Support/Sinlu Sensor"
ups_found=0
if [ "$system" = Darwin ]; then
    { [ -e "$ups_agent" ] || [ -d "$ups_support" ]; } && ups_found=1
else
    { [ -e "$ups_unit" ] || [ -d /usr/local/lib/sinlu-sensor ] || [ -d /var/lib/sinlu-sensor-ups ]; } && ups_found=1
fi
if [ "$found" = 0 ] && [ "$ups_found" = 0 ]; then
    say "Sinlú Sensor isn’t on $this, so there’s nothing to remove."
    exit 0
fi

( exec </dev/tty ) 2>/dev/null || fail 'Run the remove command in a terminal, so it can ask you first.'
if ! ask "  Remove Sinlú Sensor and its settings from $this?"; then
    say ''
    say 'Nothing was removed.'
    exit 0
fi
say ''

scratch=$(mktemp -d)
log=$scratch/remove.log
: > "$log"
cleanup() {
    stop_spinner
    rm -rf -- "$scratch"
}
trap cleanup EXIT
trap 'exit 1' HUP INT TERM

# On Linux the UPS helper's files belong to root, and Docker may too.
if [ "$system" = Linux ] && [ "$ups_found" = 1 ]; then
    ask_for_password 'Removing it needs your password.'
fi

use_root=0
docker_cli() {
    if [ "$use_root" = 1 ]; then
        as_root env COMPOSE_ANSI=never COMPOSE_PROGRESS=plain docker "$@"
    else
        COMPOSE_ANSI=never COMPOSE_PROGRESS=plain docker "$@"
    fi
}
ups_overlay=
compose() {
    if [ -n "$ups_overlay" ]; then
        docker_cli compose -f "$compose_file" -f "$ups_overlay" "$@"
    else
        docker_cli compose -f "$compose_file" "$@"
    fi
}
local_docker() {
    context=$("$@" context show) || return 1
    endpoint=$("$@" context inspect "$context" --format '{{.Endpoints.docker.Host}}') || return 1
    case "$endpoint" in unix://*) return 0 ;; esac
    return 1
}
wait_for_docker() {
    attempts=0
    until docker info >/dev/null 2>&1; do
        attempts=$((attempts + 1))
        [ "$attempts" -lt 90 ] || return 1
        sleep 2
    done
}

if [ "$found" = 1 ]; then
    if [ "$system" = Darwin ]; then
        desktop_app=/Applications/Docker.app
        [ -d "$desktop_app" ] || desktop_app=$HOME/Applications/Docker.app
        PATH=$PATH:$HOME/.docker/bin:$desktop_app/Contents/Resources/bin
        export PATH
    fi
    command -v docker >/dev/null 2>&1 || fail "$docker_name isn’t on $this, so Sinlú Sensor can’t be removed with it. Install $docker_name, then run the remove command again."
    local_docker docker 2>/dev/null \
        || fail 'Docker is set to use another computer. Run “docker context use default”, then run the remove command again.'
    if ! docker info >/dev/null 2>&1; then
        if [ "$system" = Darwin ]; then
            note 'Opening Docker Desktop, which Sinlú Sensor runs in.'
            open -a "$desktop_app"
            run 'Waiting for Docker Desktop to start' 'Docker is running' \
                'Docker Desktop didn’t finish starting. Open it, wait until it says it’s running, then run the remove command again.' \
                wait_for_docker
        else
            ask_for_password 'Docker on this computer needs your password.'
            as_root docker info >/dev/null 2>"$log" \
                || fail 'Docker isn’t running. Start it with “sudo systemctl start docker”, then run the remove command again.'
            use_root=1
        fi
    fi
    cd "$install_dir"
    [ -f compose.usb-ups.yaml ] && ups_overlay=compose.usb-ups.yaml

    # Disconnect first, while Sinlú Sensor can still reach Sinlú: the sensor
    # stays in the app, with its history, free to get another device.
    started=0
    if ! compose exec -T sensor true >/dev/null 2>&1; then
        step 'Starting Sinlú Sensor to disconnect it' compose up -d --wait --wait-timeout 60 --pull never
        [ "$status" != 0 ] || started=1
    fi
    paired=0
    if compose exec -T sensor python3 -m sinlu_sensor --json status </dev/null 2>/dev/null | grep -q '"paired": true'; then
        paired=1
    elif ! compose exec -T sensor true >/dev/null 2>&1; then
        paired=unknown
    fi
    if [ "$paired" = 1 ]; then
        step 'Disconnecting from your sensor' compose exec -T sensor python3 -m sinlu_sensor disconnect --yes
        if [ "$status" = 0 ]; then
            check 'Disconnected from your sensor'
        else
            printf '  %s–%s Couldn’t disconnect from your sensor\n' "$dim" "$reset" >&2
            note 'Sinlú couldn’t be reached. Check the internet connection and run the remove command again,'
            note 'or remove it now and delete the sensor in the Sinlú app if you don’t need it.'
            if ! ask '  Remove it anyway?'; then
                [ "$started" = 0 ] || compose stop >/dev/null 2>&1 || :
                say ''
                say 'Nothing was removed.'
                exit 0
            fi
        fi
    elif [ "$paired" = unknown ]; then
        printf '  %s–%s Couldn’t check if it’s connected to a sensor\n' "$dim" "$reset" >&2
        note 'If it is, the sensor stays in the Sinlú app. Delete it there if you don’t need it.'
    fi

    # Only the files the installer made, so a folder someone pointed
    # SINLU_INSTALL_DIR at never loses anything else.
    remove_setup() {
        compose down --volumes --rmi all --remove-orphans
        rm -f -- compose.yaml compose.macos.yaml compose.usb-ups.yaml .env sinlu-sensor-ca.cer
        rmdir power 2>/dev/null || :
    }
    run 'Removing Sinlú Sensor' 'Removed Sinlú Sensor and its settings' \
        'Sinlú Sensor couldn’t be removed. Run the remove command again; if it happens again, restart Docker first.' \
        remove_setup
    cd /
fi

if [ "$ups_found" = 1 ]; then
    remove_usb_ups() {
        if [ "$system" = Darwin ]; then
            if /bin/launchctl print "gui/$(id -u)/$ups_agent_name" >/dev/null 2>&1; then
                /bin/launchctl bootout "gui/$(id -u)/$ups_agent_name"
            fi
            rm -f -- "$ups_agent"
            rm -rf -- "$ups_support"
        else
            if [ -e "$ups_unit" ]; then
                as_root systemctl disable --now sinlu-sensor-ups.service
                as_root rm -f -- "$ups_unit"
                as_root systemctl daemon-reload
            fi
            as_root rm -rf -- /usr/local/lib/sinlu-sensor /var/lib/sinlu-sensor-ups
        fi
    }
    run 'Removing its UPS access' 'Removed its UPS access' \
        'Its UPS access couldn’t be removed. Run the remove command again.' \
        remove_usb_ups
fi

left=
if [ "$found" = 1 ] && ! rmdir -- "$install_dir" 2>/dev/null; then
    case "$install_dir" in
        "$HOME"/*) left="~${install_dir#"$HOME"}" ;;
        *) left=$install_dir ;;
    esac
fi

printf '\n%sDone.%s Sinlú Sensor is off %s.\n' "$bold" "$reset" "$this" >&2
say "${dim}Your sensor and its history are still in the Sinlú app.${reset}"
say "${dim}$docker_name is still installed.${reset}"
if [ -n "$left" ]; then
    say "${dim}$left still has files that aren’t Sinlú Sensor’s, so it was left as it is.${reset}"
fi
say ''
