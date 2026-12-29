#!/bin/sh

ENABLED="$(uci -q get manaray.global.enabled || echo 0)"
ENABLE_TPROXY="$(uci -q get manaray.global.enable_tproxy || echo 0)"

[ "$ENABLED" = "1" ] && [ "$ENABLE_TPROXY" = "1" ] || exit 0

if ! nft list table inet manaray_tproxy >/dev/null 2>&1; then
	/usr/libexec/manaray/tproxy.sh start >/dev/null 2>&1
fi
