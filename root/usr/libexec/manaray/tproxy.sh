#!/bin/sh

NAME="manaray"
RUNTIME_DIR="/var/etc/manaray"
NFT_FILE="${RUNTIME_DIR}/tproxy.nft"
STATE_FILE="${RUNTIME_DIR}/tproxy.state"
FP_FILE="${RUNTIME_DIR}/tproxy.fp"
NFT_TABLE="inet manaray_tproxy"

load_cfg() {
	PROXY_MODE="$(uci -q get ${NAME}.global.proxy_mode)"
	[ -z "$PROXY_MODE" ] && PROXY_MODE="tproxy"
	IPV6_PROXY="$(uci -q get ${NAME}.global.ipv6_proxy)"
	[ -z "$IPV6_PROXY" ] && IPV6_PROXY="0"
	LAN_IFNAME="$(uci -q get ${NAME}.global.lan_ifname)"
	[ -z "$LAN_IFNAME" ] && LAN_IFNAME="br-lan"
	TPROXY_PORT="$(uci -q get ${NAME}.global.tproxy_port)"
	[ -z "$TPROXY_PORT" ] && TPROXY_PORT="10809"
	TPROXY_MARK="$(uci -q get ${NAME}.global.tproxy_mark)"
	[ -z "$TPROXY_MARK" ] && TPROXY_MARK="0x1"
	ROUTE_TABLE="$(uci -q get ${NAME}.global.route_table)"
	[ -z "$ROUTE_TABLE" ] && ROUTE_TABLE="100"
	OUTBOUND_MARK="$(uci -q get ${NAME}.global.outbound_mark)"
	[ -z "$OUTBOUND_MARK" ] && OUTBOUND_MARK="255"
}

validate_cfg() {
	case "$TPROXY_PORT" in ''|*[!0-9]*) TPROXY_PORT="10809" ;; esac
	if [ "$TPROXY_PORT" -lt 1 ] || [ "$TPROXY_PORT" -gt 65535 ]; then TPROXY_PORT="10809"; fi
	case "$ROUTE_TABLE" in ''|*[!0-9A-Za-z_-]*) ROUTE_TABLE="100" ;; esac
	case "$OUTBOUND_MARK" in ''|*[!0-9xXa-fA-F]*) OUTBOUND_MARK="255" ;; esac
	case "$TPROXY_MARK" in ''|*[!0-9xXa-fA-F]*) TPROXY_MARK="0x1" ;; esac
	case "$LAN_IFNAME" in ''|*[!0-9A-Za-z_.-]*) LAN_IFNAME="br-lan" ;; esac
	command -v nft >/dev/null 2>&1 || {
		echo "nft not found" >&2
		return 1
	}
	command -v ip >/dev/null 2>&1 || {
		echo "ip not found" >&2
		return 1
	}
	return 0
}

fingerprint() {
	printf '%s\n' "mode=$1" "lan=$LAN_IFNAME" "port=$TPROXY_PORT" "mark=$TPROXY_MARK" "table=$ROUTE_TABLE" "omark=$OUTBOUND_MARK" "ipv6=$IPV6_PROXY"
}

cleanup_rules() {
	command -v nft >/dev/null 2>&1 && nft delete table $NFT_TABLE >/dev/null 2>&1 || true
	# 状态文件第2/3行为启动时的 mark/路由表，UCI 改过值后靠它才能删净旧规则
	local saved_mark="" saved_table=""
	if [ -f "$STATE_FILE" ]; then
		saved_mark="$(sed -n '2p' "$STATE_FILE" 2>/dev/null)"
		saved_table="$(sed -n '3p' "$STATE_FILE" 2>/dev/null)"
	fi
	if command -v ip >/dev/null 2>&1; then
		for mk in "$TPROXY_MARK" "$saved_mark"; do
			[ -n "$mk" ] || continue
			for tb in "$ROUTE_TABLE" "$saved_table"; do
				[ -n "$tb" ] || continue
				while ip rule del fwmark "$mk" table "$tb" >/dev/null 2>&1; do :; done
				ip route del local 0.0.0.0/0 dev lo table "$tb" >/dev/null 2>&1 || true
				while ip -6 rule del fwmark "$mk" table "$tb" >/dev/null 2>&1; do :; done
				ip -6 route del local ::/0 dev lo table "$tb" >/dev/null 2>&1 || true
			done
		done
	fi
	rm -f "$NFT_FILE" "$STATE_FILE" "$FP_FILE"
}

write_state() {
	# $1=mode；状态文件：行1模式（兼容旧读取方），行2 mark，行3路由表
	{
		printf '%s\n' "$1"
		printf '%s\n' "$TPROXY_MARK"
		printf '%s\n' "$ROUTE_TABLE"
	} > "$STATE_FILE"
	fingerprint "$1" > "$FP_FILE"
}

is_applied() {
	local want="$1"
	[ -f "$STATE_FILE" ] || return 1
	[ -f "$FP_FILE" ] || return 1
	[ "$(sed -n '1p' "$STATE_FILE" 2>/dev/null)" = "$want" ] || return 1
	[ "$(fingerprint "$want")" = "$(cat "$FP_FILE" 2>/dev/null)" ] || return 1
	command -v nft >/dev/null 2>&1 || return 1
	nft list table $NFT_TABLE >/dev/null 2>&1 || return 1
	if [ "$want" = "tproxy" ]; then
		command -v ip >/dev/null 2>&1 || return 1
		ip rule show fwmark "$TPROXY_MARK" 2>/dev/null | grep -q "lookup $ROUTE_TABLE" || return 1
		ip route show table "$ROUTE_TABLE" 2>/dev/null | grep -q '^local 0\.0\.0\.0/0' || return 1
		if [ "$IPV6_PROXY" = "1" ]; then
			ip -6 rule show fwmark "$TPROXY_MARK" 2>/dev/null | grep -q "lookup $ROUTE_TABLE" || return 1
			ip -6 route show table "$ROUTE_TABLE" 2>/dev/null | grep -q '^local ::/0' || return 1
		fi
	fi
	return 0
}

setup_tproxy() {
	mkdir -p "$RUNTIME_DIR"
	validate_cfg || return 1
	if is_applied "tproxy"; then
		return 0
	fi
	cleanup_rules

	ip rule del fwmark "$TPROXY_MARK" table "$ROUTE_TABLE" 2>/dev/null || true
	ip rule add fwmark "$TPROXY_MARK" table "$ROUTE_TABLE"
	ip route del local 0.0.0.0/0 dev lo table "$ROUTE_TABLE" 2>/dev/null || true
	ip route add local 0.0.0.0/0 dev lo table "$ROUTE_TABLE"

	if [ "$IPV6_PROXY" = "1" ]; then
		ip -6 rule del fwmark "$TPROXY_MARK" table "$ROUTE_TABLE" 2>/dev/null || true
		ip -6 rule add fwmark "$TPROXY_MARK" table "$ROUTE_TABLE"
		ip -6 route del local ::/0 dev lo table "$ROUTE_TABLE" 2>/dev/null || true
		ip -6 route add local ::/0 dev lo table "$ROUTE_TABLE"
	fi

	cat > "$NFT_FILE" <<EOF
table ${NFT_TABLE} {
	set bypass_ipv4 {
		type ipv4_addr
		flags interval
		elements = {
			0.0.0.0/8, 10.0.0.0/8, 100.64.0.0/10, 127.0.0.0/8,
			169.254.0.0/16, 172.16.0.0/12, 192.168.0.0/16,
			224.0.0.0/4, 240.0.0.0/4
		}
	}

	set bypass_ipv6 {
		type ipv6_addr
		flags interval
		elements = {
			::/128, ::1/128, fc00::/7, fe80::/10, ff00::/8
		}
	}

	chain prerouting {
		type filter hook prerouting priority mangle; policy accept;
		iifname != "${LAN_IFNAME}" return
		meta mark ${OUTBOUND_MARK} return
		ip daddr @bypass_ipv4 return
		ip6 daddr @bypass_ipv6 return
		meta l4proto { tcp, udp } tproxy ip to 127.0.0.1:${TPROXY_PORT} meta mark set ${TPROXY_MARK} accept
EOF

	if [ "$IPV6_PROXY" = "1" ]; then
		cat >> "$NFT_FILE" <<EOF
		meta l4proto { tcp, udp } tproxy ip6 to [::1]:${TPROXY_PORT} meta mark set ${TPROXY_MARK} accept
EOF
	fi

	cat >> "$NFT_FILE" <<EOF
	}
}
EOF

	nft -f "$NFT_FILE" || {
		cleanup_rules
		return 1
	}
	write_state "tproxy"
}

setup_redirect() {
	mkdir -p "$RUNTIME_DIR"
	validate_cfg || return 1
	if is_applied "redirect"; then
		return 0
	fi
	cleanup_rules

	cat > "$NFT_FILE" <<EOF
table ${NFT_TABLE} {
	set bypass_ipv4 {
		type ipv4_addr
		flags interval
		elements = {
			0.0.0.0/8, 10.0.0.0/8, 100.64.0.0/10, 127.0.0.0/8,
			169.254.0.0/16, 172.16.0.0/12, 192.168.0.0/16,
			224.0.0.0/4, 240.0.0.0/4
		}
	}

	chain prerouting {
		type nat hook prerouting priority dstnat; policy accept;
		iifname != "${LAN_IFNAME}" return
		meta mark ${OUTBOUND_MARK} return
		ip daddr @bypass_ipv4 return
		meta l4proto tcp redirect to :${TPROXY_PORT}
	}
}
EOF

	nft -f "$NFT_FILE" || {
		cleanup_rules
		return 1
	}
	write_state "redirect"
}

load_cfg

case "$1" in
	start|restart)
		case "$PROXY_MODE" in
			redirect)
				setup_redirect
				;;
			tproxy)
				setup_tproxy
				;;
			none|"")
				if [ -f "$STATE_FILE" ] || nft list table $NFT_TABLE >/dev/null 2>&1; then
					cleanup_rules
				fi
				;;
			*)
				echo "Unsupported proxy_mode: $PROXY_MODE" >&2
				cleanup_rules
				exit 1
				;;
		esac
		;;
	stop)
		cleanup_rules
		;;
	status)
		if [ -f "$STATE_FILE" ]; then
			head -n 1 "$STATE_FILE"
			exit 0
		else
			echo "stopped"
			exit 1
		fi
		;;
	*)
		echo "Usage: $0 {start|stop|restart|status}"
		exit 1
		;;
esac
