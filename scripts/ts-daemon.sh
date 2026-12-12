#!/bin/sh
# Tailscale daemon lifecycle manager for ASUS RT-AX82U.
set -u
umask 077

TS_ROOT="${TS_ROOT:-/jffs/.tailscale}"
TS_IF="${TS_IF:-tailscale0}"
STATE="${STATE:-$TS_ROOT/tailscaled.state}"
SOCK_PRIMARY="${SOCK:-/var/run/tailscale/tailscaled.sock}"
SOCK_FALLBACK="/tmp/tailscaled.sock"
SOCK="$SOCK_PRIMARY"
LOG="${LOG:-/tmp/tailscaled.log}"
PIDFILE="$TS_ROOT/tailscaled.pid"
PORT="${PORT:-41641}"
RULES_SH="${RULES_SH:-/jffs/scripts/ts-rules.sh}"

resolve_bin() {
    for _p in "/jffs/tailscale/$1" "/koolshare/$1" \
              "/jffs/.koolshare/$1" "/usr/sbin/$1" \
              "/usr/bin/$1" "/opt/bin/$1" "/opt/sbin/$1"; do
        if [ -x "$_p" ]; then echo "$_p"; return 0; fi
    done
    return 1
}
TSD_BIN="${TSD_BIN:-$(resolve_bin tailscaled 2>/dev/null || true)}"

select_socket() {
    if [ -S "$SOCK_PRIMARY" ]; then SOCK="$SOCK_PRIMARY"
    elif [ -S "$SOCK_FALLBACK" ]; then SOCK="$SOCK_FALLBACK"
    else SOCK="$SOCK_PRIMARY"
    fi
}

find_our_pid() {
    for _f in /proc/[0-9]*/cmdline; do
        [ -r "$_f" ] || continue
        _cmd="$(tr '\000' ' ' < "$_f" 2>/dev/null)"
        case "$_cmd" in
            *tailscaled*"state=$STATE"*)
                _p="${_f#/proc/}"
                _p="${_p%/cmdline}"
                case "$_p" in ''|*[!0-9]*) continue ;; esac
                echo "$_p"
                return 0
                ;;
        esac
    done
    return 1
}

is_ours() {
    _p="$(cat "$PIDFILE" 2>/dev/null)" || _p=""
    case "$_p" in
        ''|*[!0-9]*) _p="" ;;
    esac

    if [ -n "$_p" ] && kill -0 "$_p" 2>/dev/null &&
       [ -r "/proc/$_p/cmdline" ]; then
        _cmd="$(tr '\000' ' ' < "/proc/$_p/cmdline" 2>/dev/null)"
        case "$_cmd" in
            *tailscaled*"state=$STATE"*) return 0 ;;
        esac
    fi

    # Recover a lost/stale pidfile by locating the daemon with this exact state path.
    _p="$(find_our_pid)" || return 1
    write_pid "$_p" || return 1
    return 0
}
is_healthy() {
    is_ours || return 1
    select_socket
    [ -S "$SOCK" ]
}
write_pid() {
    _tmp="$PIDFILE.$$"
    printf '%s\n' "$1" > "$_tmp" || return 1
    mv -f "$_tmp" "$PIDFILE"
}
wait_ready() {
    _pid="$1"
    _i=0
    while [ "$_i" -lt 20 ]; do
        if is_ours; then
            select_socket
            [ -S "$SOCK" ] && return 0
        fi
        kill -0 "$_pid" 2>/dev/null || return 1
        _i=$((_i + 1))
        sleep 1
    done
    return 1
}

start() {
    [ -c /dev/net/tun ] || {
        echo "ts-daemon: /dev/net/tun is unavailable" >&2
        return 1
    }
    mkdir -p "$TS_ROOT" || {
        echo "ts-daemon: 无法创建状态目录 $TS_ROOT" >&2
        return 1
    }
    if is_ours; then
        select_socket
        if [ -S "$SOCK" ]; then
            if [ -x "$RULES_SH" ] && [ -d "/sys/class/net/$TS_IF" ]; then
                "$RULES_SH" check >/dev/null 2>&1
            fi
            return 0
        fi
        echo "ts-daemon: 进程存在但 socket 缺失，尝试重启" >&2
        stop
    else
        rm -f "$PIDFILE"
    fi

    if [ -z "$TSD_BIN" ] || [ ! -x "$TSD_BIN" ]; then
        echo "ts-daemon: 找不到 tailscaled 二进制" >&2
        return 1
    fi
    if ! mkdir -p "$(dirname "$SOCK_PRIMARY")" 2>/dev/null ||
       [ ! -w "$(dirname "$SOCK_PRIMARY")" ]; then
        SOCK="$SOCK_FALLBACK"
        echo "ts-daemon: socket 目录不可用，使用 $SOCK" >&2
    else
        SOCK="$SOCK_PRIMARY"
    fi
    rm -f "$SOCK"

    if [ -f "$LOG" ]; then
        _sz="$(wc -c < "$LOG" 2>/dev/null || echo 0)"
        case "$_sz" in ''|*[!0-9]*) _sz=0 ;; esac
        [ "$_sz" -gt 1048576 ] && mv -f "$LOG" "$LOG.1"
    fi

    nohup "$TSD_BIN" --state="$STATE" --socket="$SOCK" --port="$PORT" >>"$LOG" 2>&1 &
    _newpid=$!
    write_pid "$_newpid" || {
        kill "$_newpid" 2>/dev/null
        echo "ts-daemon: 无法写入 PID 文件" >&2
        return 1
    }
    if ! wait_ready "$_newpid"; then
        echo "ts-daemon: 20 秒内未就绪，检查 $LOG" >&2
        if is_ours; then stop; else rm -f "$PIDFILE"; fi
        return 1
    fi

    # Socket readiness can precede tailscale0; watchdog retries rules later.
    if [ -x "$RULES_SH" ] && [ -d "/sys/class/net/$TS_IF" ]; then
        "$RULES_SH" check >>"$LOG" 2>&1 ||
            echo "$(date) ts-daemon: rules check failed" >> "$LOG"
    fi
    return 0
}

stop() {
    _owned=0
    if is_ours; then
        _owned=1
        _p="$(cat "$PIDFILE")"
        kill -TERM "$_p" 2>/dev/null
        _i=0
        while [ "$_i" -lt 10 ]; do
            kill -0 "$_p" 2>/dev/null || break
            sleep 1
            _i=$((_i + 1))
        done
        if is_ours; then kill -9 "$_p" 2>/dev/null; fi
    fi
    rm -f "$PIDFILE"
    if [ "$_owned" -eq 1 ]; then
        rm -f "$SOCK_PRIMARY" "$SOCK_FALLBACK"
    fi
    return 0
}
status() {
    if is_ours; then
        select_socket
        if [ -S "$SOCK" ]; then
            echo "running pid=$(cat "$PIDFILE") bin=$TSD_BIN socket=$SOCK"
            return 0
        fi
        echo "degraded: process exists but socket is missing pid=$(cat "$PIDFILE")"
        return 1
    fi
    echo "stopped bin=${TSD_BIN:-未找到}"
    return 1
}
check() {
    mkdir -p "$TS_ROOT" 2>/dev/null
    if is_healthy; then return 0; fi
    echo "$(date) ts-daemon: daemon/socket unhealthy; restarting" >> "$TS_ROOT/watchdog.log"
    stop
    sleep 1
    start
}

case "${1:-}" in
    start)   start ;;
    stop)    stop ;;
    restart) stop; sleep 1; start ;;
    status)  status ;;
    check)   check ;;
    bin)     echo "${TSD_BIN:-未找到}" ;;
    log)     tail -n 40 "$LOG" 2>/dev/null ;;
    *) echo "usage: $0 {start|stop|restart|status|check|log|bin}"; exit 2 ;;
esac
exit $?
