#!/bin/sh

CONF_DIR="/var/etc/manaray"
NFT_FILE="$CONF_DIR/tproxy.nft"
TABLE_NAME="manaray_tproxy"

load_opts() {
	TPROXY_PORT="$(uci -q get manaray.global.tproxy_port || echo 10809)"
	TPROXY_MARK="$(uci -q get manaray.global.tproxy_mark || echo 0x1)"
	ROUTE_TABLE="$(uci -q get manaray.global.route_table || echo 100)"
	OUTBOUND_MARK="$(uci -q get manaray.global.outbound_mark || echo 255)"
	IPV6_PROXY="$(uci -q get manaray.global.ipv6_proxy || echo 1)"
	LAN_IFNAME="$(uci -q get manaray.global.lan_ifname || echo br-lan)"
}

outmark_hex() {
	printf "0x%x" "$1" 2>/dev/null || echo "0xff"
}

write_nft() {
	mkdir -p "$CONF_DIR"
	local om_hex if_match
	om_hex="$(outmark_hex "$OUTBOUND_MARK")"
	if_match="iifname != \"$LAN_IFNAME\" return"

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
		type filter hook prerouting priority mangle; policy accept;
		meta l4proto { tcp, udp } socket transparent 1 meta mark set $TPROXY_MARK accept
	}

	chain prerouting {
		type filter hook prerouting priority mangle; policy accept;
		$if_match
		meta mark $om_hex return
		fib daddr type { broadcast, multicast } return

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

apply_routes() {
	ip rule show | grep -q "fwmark $TPROXY_MARK lookup $ROUTE_TABLE" || \
		ip rule add fwmark "$TPROXY_MARK" lookup "$ROUTE_TABLE" pref "$ROUTE_TABLE"
	ip route show table "$ROUTE_TABLE" | grep -q "local default dev lo" || \
		ip route add local 0.0.0.0/0 dev lo table "$ROUTE_TABLE"

	if [ "$IPV6_PROXY" = "1" ]; then
		ip -6 rule show | grep -q "fwmark $TPROXY_MARK lookup $ROUTE_TABLE" || \
			ip -6 rule add fwmark "$TPROXY_MARK" lookup "$ROUTE_TABLE" pref "$ROUTE_TABLE"
		ip -6 route show table "$ROUTE_TABLE" | grep -q "local ::/0 dev lo" || \
			ip -6 route add local ::/0 dev lo table "$ROUTE_TABLE"
	fi
}

clear_routes() {
	ip rule show | grep -q "fwmark $TPROXY_MARK lookup $ROUTE_TABLE" && \
		ip rule del fwmark "$TPROXY_MARK" lookup "$ROUTE_TABLE" pref "$ROUTE_TABLE" 2>/dev/null
	ip route flush table "$ROUTE_TABLE" 2>/dev/null

	ip -6 rule show | grep -q "fwmark $TPROXY_MARK lookup $ROUTE_TABLE" && \
		ip -6 rule del fwmark "$TPROXY_MARK" lookup "$ROUTE_TABLE" pref "$ROUTE_TABLE" 2>/dev/null
	ip -6 route flush table "$ROUTE_TABLE" 2>/dev/null
}

start_tproxy() {
	load_opts
	nft delete table inet "$TABLE_NAME" >/dev/null 2>&1
	write_nft
	apply_routes
	nft -f "$NFT_FILE"
}

stop_tproxy() {
	load_opts
	nft delete table inet "$TABLE_NAME" >/dev/null 2>&1
	clear_routes
	rm -f "$NFT_FILE"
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
