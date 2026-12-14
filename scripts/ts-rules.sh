#!/bin/sh
# Routing/firewall rules for ASUS RT-AX82U.
# IPv4: tailscale0 -> br0 -> proxy gateway 192.168.50.3.
# IPv6: tailscale0 -> unreachable default.
set -u

LAN_IF="${LAN_IF:-br0}"
LAN_NET="${LAN_NET:-192.168.50.0/24}"
LAN_IP="${LAN_IP:-192.168.50.1}"
PROXY_GW="${PROXY_GW:-192.168.50.3}"
TS_IF="${TS_IF:-tailscale0}"
TS_NET="${TS_NET:-100.64.0.0/10}"
TABLE="${TABLE:-1000}"
PRIO="${PRIO:-5105}"
PORT="${PORT:-41641}"
OWN_DIR="${OWN_DIR:-/tmp/ts-rules-owned}"

mark_owned() {
    mkdir -p "$OWN_DIR" || return 1
    : > "$OWN_DIR/$1"
}

v4_count() {
    ip rule show 2>/dev/null | grep -c "^$PRIO:.*iif $TS_IF lookup $TABLE$"
}
v6_count() {
    ip -6 rule show 2>/dev/null | grep -c "^$PRIO:.*iif $TS_IF lookup $TABLE$"
}
have_nat() {
    iptables -t nat -C POSTROUTING -s "$TS_NET" -o "$LAN_IF" \
        -j SNAT --to-source "$LAN_IP" 2>/dev/null
}

forward_rule_is_correct() {
    iptables -S FORWARD 2>/dev/null | awk \
        -v ts="$TS_IF" -v lan="$LAN_IF" '
        $1 == "-A" && $2 == "FORWARD" {
            n++
            if ($0 == "-A FORWARD -i " ts " -o " lan " -j ACCEPT") {
                rule_count++
                rule_pos = n
            }
            if ($0 == "-A FORWARD -j DROP" && drop_pos == 0)
                drop_pos = n
        }
        END {
            # Keep this as the final explicit rule before the catch-all DROP.
            # If no catch-all DROP exists, keep it at the end of the chain.
            if (rule_count == 1 &&
                ((drop_pos > 0 && rule_pos == drop_pos - 1) ||
                 (drop_pos == 0 && rule_pos == n)))
                exit 0
            exit 1
        }
    '
}

ensure_forward() {
    if ! forward_rule_is_correct; then
        while iptables -D FORWARD -i "$TS_IF" -o "$LAN_IF" \
            -j ACCEPT 2>/dev/null; do :; done

        _pos="$(iptables -S FORWARD 2>/dev/null | awk '
            $1 == "-A" && $2 == "FORWARD" {
                n++
                if ($0 == "-A FORWARD -j DROP") {
                    print n
                    found = 1
                    exit
                }
            }
            END { if (!found) print n + 1 }
        ')"
        case "$_pos" in
            ''|*[!0-9]*) echo "ERROR: cannot determine FORWARD insertion position"; return 1 ;;
        esac
        iptables -I FORWARD "$_pos" -i "$TS_IF" -o "$LAN_IF" -j ACCEPT || return 1
    fi
    mark_owned forward
}

ensure_v4_rule() {
    _n="$(v4_count)"
    [ "$_n" = "1" ] && return 0
    while ip rule del iif "$TS_IF" lookup "$TABLE" priority "$PRIO" 2>/dev/null; do :; done
    ip rule add iif "$TS_IF" lookup "$TABLE" priority "$PRIO"
}
ensure_v6_rule() {
    _n="$(v6_count)"
    [ "$_n" = "1" ] && return 0
    while ip -6 rule del iif "$TS_IF" lookup "$TABLE" priority "$PRIO" 2>/dev/null; do :; done
    ip -6 rule add iif "$TS_IF" lookup "$TABLE" priority "$PRIO"
}

ensure_input_rules() {
    iptables -C INPUT -p udp --dport "$PORT" -j ACCEPT 2>/dev/null ||
        iptables -I INPUT 1 -p udp --dport "$PORT" -j ACCEPT || return 1
    mark_owned input_udp4 || return 1

    ip6tables -C INPUT -p udp --dport "$PORT" -j ACCEPT 2>/dev/null ||
        ip6tables -I INPUT 1 -p udp --dport "$PORT" -j ACCEPT || return 1
    mark_owned input_udp6 || return 1

    # Allow router Web UI over Tailscale (HTTP port 80 only).
    # Record ownership only when this script actually inserts the rule.
    if ! iptables -C INPUT -i "$TS_IF" -p tcp --dport 80 -j ACCEPT 2>/dev/null; then
        iptables -I INPUT 1 -i "$TS_IF" -p tcp --dport 80 -j ACCEPT || return 1
        mark_owned input_http || return 1
    fi

    iptables -C INPUT -i "$TS_IF" -p tcp --dport 22 -j ACCEPT 2>/dev/null ||
        iptables -I INPUT 1 -i "$TS_IF" -p tcp --dport 22 -j ACCEPT || return 1
    mark_owned input_ssh
}

ensure_nat() {
    have_nat || iptables -t nat -I POSTROUTING 1 -s "$TS_NET" -o "$LAN_IF" \
        -j SNAT --to-source "$LAN_IP" || return 1
    mark_owned snat
}

apply() {
    [ -d "/sys/class/net/$TS_IF" ] || { echo "ERROR: $TS_IF does not exist"; return 1; }
    [ -d "/sys/class/net/$LAN_IF" ] || { echo "ERROR: $LAN_IF does not exist"; return 1; }
    mkdir -p "$OWN_DIR" || { echo "ERROR: cannot create ownership directory"; return 1; }

    ip route replace "$LAN_NET" dev "$LAN_IF" table "$TABLE" || return 1
    ip route replace default via "$PROXY_GW" dev "$LAN_IF" table "$TABLE" || return 1
    ip -6 route replace unreachable default table "$TABLE" || return 1

    ensure_v4_rule || return 1
    ensure_v6_rule || return 1
    ensure_input_rules || return 1
    ensure_forward || return 1
    ensure_nat || return 1

    echo "Tailscale routing/firewall rules applied."
}

clean_owned_rule() {
    _name="$1"
    [ -f "$OWN_DIR/$_name" ] || return 0
    case "$_name" in
        forward)
            while iptables -D FORWARD -i "$TS_IF" -o "$LAN_IF" -j ACCEPT 2>/dev/null; do :; done
            ;;
        snat)
            while iptables -t nat -D POSTROUTING -s "$TS_NET" -o "$LAN_IF" \
                -j SNAT --to-source "$LAN_IP" 2>/dev/null; do :; done
            ;;
        input_udp4)
            while iptables -D INPUT -p udp --dport "$PORT" -j ACCEPT 2>/dev/null; do :; done
            ;;
        input_udp6)
            while ip6tables -D INPUT -p udp --dport "$PORT" -j ACCEPT 2>/dev/null; do :; done
            ;;
        input_ssh)
            while iptables -D INPUT -i "$TS_IF" -p tcp --dport 22 -j ACCEPT 2>/dev/null; do :; done
            ;;
        input_http)
            iptables -D INPUT -i "$TS_IF" -p tcp --dport 80 -j ACCEPT 2>/dev/null || true
            ;;
    esac
    rm -f "$OWN_DIR/$_name"
}

clean() {
    # Firewall rules are removed only if apply() recorded ownership in this boot.
    clean_owned_rule forward
    clean_owned_rule snat
    clean_owned_rule input_udp4
    clean_owned_rule input_udp6
    clean_owned_rule input_ssh
    clean_owned_rule input_http

    while ip rule del iif "$TS_IF" lookup "$TABLE" priority "$PRIO" 2>/dev/null; do :; done
    while ip -6 rule del iif "$TS_IF" lookup "$TABLE" priority "$PRIO" 2>/dev/null; do :; done
    ip route flush table "$TABLE" 2>/dev/null
    ip -6 route flush table "$TABLE" 2>/dev/null
    rmdir "$OWN_DIR" 2>/dev/null
    echo "Tailscale custom rules cleaned."
}

show() {
    echo "===== IPv4 policy rule ====="
    ip rule show | grep -E "^$PRIO:" || true
    echo "===== IPv6 policy rule ====="
    ip -6 rule show | grep -E "^$PRIO:" || true
    echo "===== IPv4 table $TABLE ====="
    ip route show table "$TABLE"
    echo "===== IPv6 table $TABLE ====="
    ip -6 route show table "$TABLE"
    echo "===== Tailscale FORWARD rule ====="
    iptables -S FORWARD 2>/dev/null | grep -F -- "-i $TS_IF -o $LAN_IF -j ACCEPT" || true
    echo "===== Custom SNAT ====="
    iptables -t nat -S POSTROUTING 2>/dev/null | grep -F -- "-s $TS_NET -o $LAN_IF" || true
    echo "===== Ownership markers ====="
    ls -l "$OWN_DIR" 2>/dev/null || true
}

case "${1:-}" in
    apply) apply ;;
    check) [ -d "/sys/class/net/$TS_IF" ] || exit 0; apply ;;
    clean) clean ;;
    show) show ;;
    *) echo "Usage: $0 {apply|check|clean|show}"; exit 2 ;;
esac
exit $?
