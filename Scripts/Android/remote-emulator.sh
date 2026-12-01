#!/bin/bash
#
# Bring the remote PC's emulator up as a device of this Mac's own adb server.
#
# The PC (an ssh alias in $FA_REMOTE_EMULATOR_HOST) runs an x86_64 emulator; an
# ssh tunnel carries its adbd port to 127.0.0.1:15555 here, and `adb connect`
# makes it a TCP device of the local server. Forwards, LLDB and Gradle then treat
# it as local, selected by ANDROID_SERIAL. See Android/docs/remote-emulator.md.
#
# Usage: Scripts/Android/remote-emulator.sh up|down|restart|serial
#
#   up       exit 0 once the device is booted and connected, else non-zero with
#            a one-line reason on stderr. Starts the emulator through the
#            PC's FAEmulator task when it isn't running
#   down     stop the PC's emulator, disconnect it and close the tunnel
#   restart [--cold] [--force]
#            force-kill the PC's emulator, even a stuck one, then `up`.
#            --cold boots without loading the quick-boot snapshot; --force
#            skips the emulator lock, for when its holder is stuck on the device
#   serial   print the device's serial
#
# Environment: FA_REMOTE_EMULATOR_HOST, ANDROID_HOME / ANDROID_SDK_ROOT,
# BOOT_TIMEOUT (seconds `up` waits for a boot: 180, 300 after a cold restart).

set -eo pipefail

die() { echo "$*" >&2; exit 1; }

HOST="$FA_REMOTE_EMULATOR_HOST"
PORT=15555
SERIAL="127.0.0.1:$PORT"
SDK="${ANDROID_HOME:-${ANDROID_SDK_ROOT:-$HOME/Library/Android/sdk}}"
ADB="$SDK/platform-tools/adb"
SOCK="/tmp/fa-remote-adb-$HOST.sock"
# The PC's adb, for the console commands that only listen on its own loopback.
PC_ADB='"%LOCALAPPDATA%\Android\Sdk\platform-tools\adb.exe"'

SSH_OPTS=(-o BatchMode=yes -o ConnectTimeout=5 -o LogLevel=ERROR)
pc() { ssh "${SSH_OPTS[@]}" -o ControlPath="$SOCK" "$HOST" "$@" 2>/dev/null; }

with_timeout() {
    local secs=$1 pid timer status=0
    shift
    "$@" &
    pid=$!
    ( sleep "$secs"; kill "$pid" ) >/dev/null 2>&1 &
    timer=$!
    wait "$pid" || status=$?
    { kill "$timer" && wait "$timer"; } 2>/dev/null || true
    return $status
}

booted() {
    [[ "$(with_timeout 10 "$ADB" -s "$SERIAL" shell getprop sys.boot_completed 2>/dev/null | tr -d '\r')" == 1 ]]
}

locked() {
    [[ "$FA_EMULATOR_LOCK" == /tmp/fa-emulator-remote.lock ]] && return
    FA_EMULATOR_LOCK=/tmp/fa-emulator-remote.lock exec \
        "$(dirname "${BASH_SOURCE[0]}")/with-emulator-lock.sh" "${BASH_SOURCE[0]}" "$@"
}

tunnel() {
    local i
    for (( i = 0; i < 3; i++ )); do
        ssh "${SSH_OPTS[@]}" -S "$SOCK" -O check "$HOST" 2>/dev/null && return 0
        ssh "${SSH_OPTS[@]}" -f -N -M -S "$SOCK" -o ControlPersist=30m -o ServerAliveInterval=10 \
            -o ExitOnForwardFailure=yes -L "$PORT:127.0.0.1:5555" "$HOST" 2>/dev/null && return 0
        sleep 1
    done
    return 1
}

connect() {
    [[ "$(with_timeout 5 "$ADB" -s "$SERIAL" get-state 2>&1)" == *offline* ]] \
        && with_timeout 5 "$ADB" disconnect "$SERIAL" >/dev/null 2>&1
    with_timeout 10 "$ADB" connect "$SERIAL" >/dev/null 2>&1 || return 1
    [[ "$(with_timeout 5 "$ADB" -s "$SERIAL" get-state 2>/dev/null | tr -d '\r')" == device ]]
}

up() {
    [[ -n "$HOST" ]] || die "FA_REMOTE_EMULATOR_HOST is not set"
    [[ -x "$ADB" ]] || die "$ADB is missing"
    if ssh "${SSH_OPTS[@]}" -S "$SOCK" -O check "$HOST" 2>/dev/null && connect && booted; then
        return 0
    fi
    pc exit || die "$HOST is unreachable"
    tunnel || die "no ssh tunnel to $HOST"
    if connect; then
        booted && return 0
    else
        pc schtasks /run /tn FAEmulator >/dev/null || die "could not start FAEmulator on $HOST"
    fi
    local deadline=$(( SECONDS + ${BOOT_TIMEOUT:-180} ))
    until connect && booted; do
        (( SECONDS < deadline )) || die "the emulator on $HOST did not boot — try \`$0 restart --cold\`"
        sleep 3
    done
}

down() {
    [[ -n "$HOST" ]] || die "FA_REMOTE_EMULATOR_HOST is not set"
    locked down
    pc "$PC_ADB" emu kill >/dev/null || true
    with_timeout 5 "$ADB" disconnect "$SERIAL" >/dev/null 2>&1 || true
    ssh "${SSH_OPTS[@]}" -S "$SOCK" -O exit "$HOST" 2>/dev/null || true
}

# Kills every process run from the PC's emulator directory, without asking the
# emulator: `emu kill` can leave the next boot offline, and a stuck one ignores it.
# Ending the task first lets the next `schtasks /run` start a new one.
STOP_PS='
$dir = "$env:LOCALAPPDATA\Android\Sdk\emulator\*"
schtasks /end /tn FAEmulator 2>$null | Out-Null
for ($i = 0; $i -lt 20; $i++) {
    $p = Get-Process | Where-Object { $_.Path -like $dir }
    if (-not $p) { exit 0 }
    if ($i -eq 10) { $p | ForEach-Object { taskkill /F /T /PID $_.Id 2>$null | Out-Null } }
    else { $p | Stop-Process -Force -ErrorAction SilentlyContinue }
    Start-Sleep 1
}
exit 1'

restart() {
    [[ -n "$HOST" ]] || die "FA_REMOTE_EMULATOR_HOST is not set"
    local arg cold=0 force=0
    for arg; do
        case "$arg" in
            --cold)  cold=1 ;;
            --force) force=1 ;;
            *)       die "restart: unknown option $arg" ;;
        esac
    done
    (( force )) || locked restart "$@"
    pc exit || die "$HOST is unreachable"
    pc powershell -NoProfile -EncodedCommand \
        "$(printf '%s' "$STOP_PS" | iconv -t UTF-16LE | base64 | tr -d '\n')" >/dev/null \
        || die "the emulator on $HOST would not stop"
    with_timeout 5 "$ADB" disconnect "$SERIAL" >/dev/null 2>&1 || true
    if (( cold )); then
        pc 'type nul > "%USERPROFILE%\fa-emulator-cold"' || die "could not ask $HOST for a cold boot"
        BOOT_TIMEOUT="${BOOT_TIMEOUT:-300}"
    fi
    up
}

case "$1" in
    up)      up ;;
    down)    down ;;
    restart) shift; restart "$@" ;;
    serial)  echo "$SERIAL" ;;
    *)       sed -n '3,24p' "$0" | cut -c3-; exit 2 ;;
esac
