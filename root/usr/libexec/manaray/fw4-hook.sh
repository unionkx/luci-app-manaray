#!/bin/sh

ENABLED="$(uci -q get manaray.global.enabled || echo 0)"
ENABLE_TRANSPARENT="$(uci -q get manaray.global.enable_transparent)"
PROXY_MODE="$(uci -q get manaray.global.proxy_mode || echo tproxy)"

[ "$ENABLED" = "1" ] || exit 0

case "$PROXY_MODE" in
	none|off|disabled|0) ENABLE_TPROXY="0" ;;
	tproxy|redirect) ENABLE_TPROXY="1" ;;
	*)
		PROXY_MODE="tproxy"
		ENABLE_TPROXY="1"
		;;
esac
# Compat: legacy-only configs where proxy_mode is absent.
if [ -z "$(uci -q get manaray.global.proxy_mode)" ] && [ -n "$ENABLE_TRANSPARENT" ]; then
	ENABLE_TPROXY="$ENABLE_TRANSPARENT"
fi

[ "$ENABLE_TPROXY" = "1" ] || exit 0

# Avoid applying TPROXY when xray is not actually running (would blackhole traffic).
# Only match the ManaRay-managed xray instance to avoid false positives from other xray processes.
pgrep -f "xray run -c /var/etc/manaray/config.json" >/dev/null 2>&1 || exit 0

if ! nft list table inet manaray_tproxy >/dev/null 2>&1; then
	/usr/libexec/manaray/tproxy.sh start >/dev/null 2>&1
fi
