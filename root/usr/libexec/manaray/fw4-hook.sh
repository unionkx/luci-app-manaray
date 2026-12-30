#!/bin/sh

ENABLED="$(uci -q get manaray.global.enabled || echo 0)"
ENABLE_TRANSPARENT="$(uci -q get manaray.global.enable_transparent)"
if [ -z "$ENABLE_TRANSPARENT" ]; then
	ENABLE_TRANSPARENT="$(uci -q get manaray.global.enable_tproxy || echo 0)"
fi

[ "$ENABLED" = "1" ] && [ "$ENABLE_TRANSPARENT" = "1" ] || exit 0

# Avoid applying TPROXY when xray is not actually running (would blackhole traffic).
# Only match the ManaRay-managed xray instance to avoid false positives from other xray processes.
pgrep -f "xray run -c /var/etc/manaray/config.json" >/dev/null 2>&1 || exit 0

if ! nft list table inet manaray_tproxy >/dev/null 2>&1; then
	/usr/libexec/manaray/tproxy.sh start >/dev/null 2>&1
fi
