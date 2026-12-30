#!/bin/sh

CONF_DIR="/var/etc/manaray"
NFT_FILE="$CONF_DIR/tproxy.nft"
STATE_FILE="$CONF_DIR/tproxy.state"
TABLE_NAME="manaray_tproxy"

log_err() {
	logger -t manaray-tproxy -p daemon.err "$*" 2>/dev/null || true
	echo "manaray-tproxy: $*" >&2
}

is_uint() {
	case "$1" in
		''|*[!0-9]*) return 1 ;;
		*) return 0 ;;
	esac
}

is_mark() {
	case "$1" in
		'' ) return 1 ;;
		0x[0-9A-Fa-f]*|0X[0-9A-Fa-f]*)
			case "${1#??}" in ''|*[!0-9A-Fa-f]*) return 1 ;; *) return 0 ;; esac ;;
		*[!0-9]*) return 1 ;;
		*) return 0 ;;
	esac
}

is_safe_ifname() {
	case "$1" in
		''|*[!A-Za-z0-9_.:-]*) return 1 ;;
		*) return 0 ;;
	esac
}

validate_opts() {
	if ! is_uint "$TPROXY_PORT" || [ "$TPROXY_PORT" -lt 1 ] || [ "$TPROXY_PORT" -gt 65535 ]; then
		log_err "invalid tproxy_port: $TPROXY_PORT"
		return 1
	fi
	if ! is_mark "$TPROXY_MARK"; then
		log_err "invalid tproxy_mark: $TPROXY_MARK"
		return 1
	fi
	if ! is_uint "$ROUTE_TABLE" || [ "$ROUTE_TABLE" -lt 1 ] || [ "$ROUTE_TABLE" -gt 65535 ]; then
		log_err "invalid route_table: $ROUTE_TABLE"
		return 1
	fi
	if ! is_uint "$OUTBOUND_MARK" || [ "$OUTBOUND_MARK" -lt 0 ] || [ "$OUTBOUND_MARK" -gt 4294967295 ]; then
		log_err "invalid outbound_mark: $OUTBOUND_MARK"
		return 1
	fi
	case "$IPV6_PROXY" in 0|1) ;; *) log_err "invalid ipv6_proxy: $IPV6_PROXY"; return 1 ;; esac
	case "$PROXY_MODE" in tproxy|redirect) ;; *) log_err "invalid proxy_mode: $PROXY_MODE"; return 1 ;; esac
	if ! is_safe_ifname "$LAN_IFNAME"; then
		log_err "invalid lan_ifname: $LAN_IFNAME"
		return 1
	fi
	return 0
}

load_opts() {
	TPROXY_PORT="$(uci -q get manaray.global.tproxy_port || echo 10809)"
	TPROXY_MARK="$(uci -q get manaray.global.tproxy_mark || echo 0x1)"
	ROUTE_TABLE="$(uci -q get manaray.global.route_table || echo 100)"
	OUTBOUND_MARK="$(uci -q get manaray.global.outbound_mark || echo 255)"
	IPV6_PROXY="$(uci -q get manaray.global.ipv6_proxy || echo 0)"
	LAN_IFNAME="$(uci -q get manaray.global.lan_ifname || echo br-lan)"
	PROXY_MODE="$(uci -q get manaray.global.proxy_mode || echo tproxy)"
	case "$PROXY_MODE" in
		none|off|disabled|0) TPROXY_ENABLED="0" ;;
		tproxy|redirect) : ;;
		*) PROXY_MODE="tproxy" ;;
	esac
	[ "$PROXY_MODE" = "redirect" ] && IPV6_PROXY="0"
	validate_opts
}

save_state() {
	mkdir -p "$CONF_DIR"
	cat > "$STATE_FILE" <<EOF
TPROXY_MARK=$TPROXY_MARK
ROUTE_TABLE=$ROUTE_TABLE
IPV6_PROXY=$IPV6_PROXY
PROXY_MODE=$PROXY_MODE
EOF
}

load_state() {
	[ -f "$STATE_FILE" ] || return 1
	# shellcheck disable=SC1090
	. "$STATE_FILE"
	return 0
}

outmark_hex() {
	printf "0x%x" "$1" 2>/dev/null || return 1
}

write_nft() {
	mkdir -p "$CONF_DIR"
	local om_hex if_match
	om_hex="$(outmark_hex "$OUTBOUND_MARK")" || return 1
	if_match="iifname != \"$LAN_IFNAME\" return"

	if [ "$PROXY_MODE" = "redirect" ]; then
		cat <<EOF > "$NFT_FILE"
table inet $TABLE_NAME {
	set lan_bypass_v4 {
		type ipv4_addr
		flags interval
		elements = {
			0.0.0.0/8,
			10.0.0.0/8,
			100.64.0.0/10,
			127.0.0.0/8,
			169.254.0.0/16,
			172.16.0.0/12,
			192.168.0.0/16,
			224.0.0.0/4,
			240.0.0.0/4
		}
	}

	chain prerouting {
		type nat hook prerouting priority dstnat; policy accept;
		$if_match
		meta mark $om_hex return
		fib daddr type { broadcast, multicast, local } return
		meta nfproto ipv4 meta l4proto tcp ip daddr @lan_bypass_v4 return
		meta nfproto ipv4 meta l4proto tcp redirect to :$TPROXY_PORT
	}
}
EOF
		return 0
	fi

	cat <<EOF > "$NFT_FILE"
table inet $TABLE_NAME {
	set lan_bypass_v4 {
		type ipv4_addr
		flags interval
		elements = {
			0.0.0.0/8,
			10.0.0.0/8,
			100.64.0.0/10,
			127.0.0.0/8,
			169.254.0.0/16,
			172.16.0.0/12,
			192.168.0.0/16,
			224.0.0.0/4,
			240.0.0.0/4
		}
	}

	set lan_bypass_v6 {
		type ipv6_addr
		flags interval
		elements = {
			::1/128,
			fc00::/7,
			fe80::/10,
			ff00::/8
		}
	}

	chain divert {
		type filter hook prerouting priority mangle - 1; policy accept;
		meta l4proto { tcp, udp } socket transparent 1 meta mark set $TPROXY_MARK accept
	}

	chain prerouting {
		type filter hook prerouting priority mangle; policy accept;
		$if_match
		meta mark $om_hex return
		fib daddr type { broadcast, multicast, local } return

		meta nfproto ipv4 ip daddr @lan_bypass_v4 return
		meta nfproto ipv4 meta l4proto { tcp, udp } tproxy ip to 127.0.0.1:$TPROXY_PORT meta mark set $TPROXY_MARK accept
EOF

	if [ "$IPV6_PROXY" = "1" ]; then
		cat <<EOF >> "$NFT_FILE"

		meta nfproto ipv6 meta l4proto ipv6-icmp return
		meta nfproto ipv6 ip6 daddr @lan_bypass_v6 return
		meta nfproto ipv6 meta l4proto { tcp, udp } tproxy ip6 to [::1]:$TPROXY_PORT meta mark set $TPROXY_MARK accept
EOF
	fi

	cat <<EOF >> "$NFT_FILE"
	}
}
EOF
}

clear_routes_for() {
	local mark="$1"
	local table="$2"
	[ -n "$mark" ] && [ -n "$table" ] || return 0
	while ip rule show | grep -qE "fwmark $mark lookup $table([[:space:]]|$)"; do
		ip rule del fwmark "$mark" lookup "$table" 2>/dev/null || break
	done
	ip route flush table "$table" 2>/dev/null
	while ip -6 rule show | grep -qE "fwmark $mark lookup $table([[:space:]]|$)"; do
		ip -6 rule del fwmark "$mark" lookup "$table" 2>/dev/null || break
	done
	ip -6 route flush table "$table" 2>/dev/null
}

apply_routes() {
	ip rule show | grep -qE "fwmark $TPROXY_MARK lookup $ROUTE_TABLE([[:space:]]|$)" || \
		ip rule add fwmark "$TPROXY_MARK" lookup "$ROUTE_TABLE" pref "$ROUTE_TABLE"
	ip route replace local 0.0.0.0/0 dev lo table "$ROUTE_TABLE" >/dev/null 2>&1 || \
		ip route add local 0.0.0.0/0 dev lo table "$ROUTE_TABLE"

	if [ "$IPV6_PROXY" = "1" ]; then
		ip -6 rule show | grep -qE "fwmark $TPROXY_MARK lookup $ROUTE_TABLE([[:space:]]|$)" || \
			ip -6 rule add fwmark "$TPROXY_MARK" lookup "$ROUTE_TABLE" pref "$ROUTE_TABLE"
		ip -6 route replace local ::/0 dev lo table "$ROUTE_TABLE" >/dev/null 2>&1 || \
			ip -6 route add local ::/0 dev lo table "$ROUTE_TABLE"
	else
		while ip -6 rule show | grep -qE "fwmark $TPROXY_MARK lookup $ROUTE_TABLE([[:space:]]|$)"; do
			ip -6 rule del fwmark "$TPROXY_MARK" lookup "$ROUTE_TABLE" 2>/dev/null || break
		done
		ip -6 route flush table "$ROUTE_TABLE" 2>/dev/null
	fi
}

start_tproxy() {
	local old_mark old_table
	old_mark=""
	old_table=""
	if load_state; then
		old_mark="$TPROXY_MARK"
		old_table="$ROUTE_TABLE"
	fi

	load_opts || return 1
	write_nft || return 1
	if ! nft -c -f "$NFT_FILE" >/dev/null 2>&1; then
		log_err "nft check failed for $NFT_FILE"
		return 1
	fi

	# Clean stale routes from previous config if mark/table changed.
	if [ -n "$old_mark" ] && [ -n "$old_table" ]; then
		if [ "$old_mark" != "$TPROXY_MARK" ] || [ "$old_table" != "$ROUTE_TABLE" ]; then
			clear_routes_for "$old_mark" "$old_table"
		fi
	fi

	if [ "$PROXY_MODE" = "tproxy" ]; then
		apply_routes
	else
		# Redirect mode does not use fwmark policy routing.
		clear_routes_for "$TPROXY_MARK" "$ROUTE_TABLE"
	fi

	nft delete table inet "$TABLE_NAME" >/dev/null 2>&1
	if ! nft -f "$NFT_FILE"; then
		log_err "failed to load nft rules from $NFT_FILE"
		return 1
	fi
	save_state
}

stop_tproxy() {
	local s_mark s_table
	s_mark=""
	s_table=""
	if load_state; then
		s_mark="$TPROXY_MARK"
		s_table="$ROUTE_TABLE"
	fi

	# Load current config for cleanup; fall back to state/defaults if invalid.
	if ! load_opts; then
		[ -n "$s_mark" ] && TPROXY_MARK="$s_mark"
		[ -n "$s_table" ] && ROUTE_TABLE="$s_table"
	fi

	nft delete table inet "$TABLE_NAME" >/dev/null 2>&1
	# Clean by current config and also by saved state (in case config changed).
	clear_routes_for "$TPROXY_MARK" "$ROUTE_TABLE"
	if [ -n "$s_mark" ] && [ -n "$s_table" ]; then
		clear_routes_for "$s_mark" "$s_table"
	fi
	rm -f "$NFT_FILE" "$STATE_FILE"
}

case "$1" in
	start)
		start_tproxy
		;;
	stop)
		stop_tproxy
		;;
	restart)
		stop_tproxy
		start_tproxy
		;;
	status)
		nft list table inet "$TABLE_NAME" >/dev/null 2>&1 && echo "active" || echo "inactive"
		;;
	*)
		echo "Usage: $0 {start|stop|restart|status}" >&2
		exit 1
		;;
esac
