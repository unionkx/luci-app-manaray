#!/bin/sh

NAME="manaray"
RUNTIME_DIR="/var/etc/manaray"
CONFIG_FILE="${RUNTIME_DIR}/config.json"
TPROXY_SCRIPT="/usr/libexec/manaray/tproxy.sh"
XRAY_BIN="$(uci -q get ${NAME}.global.xray_bin)"
[ -z "$XRAY_BIN" ] && XRAY_BIN="/usr/bin/xray"

enabled="$(uci -q get ${NAME}.global.enabled)"
[ "$enabled" = "1" ] || exit 0

[ -s "$CONFIG_FILE" ] || exit 0

xray_running=0
if ps w 2>/dev/null | grep 'xray run -c /var/etc/manaray/config.json' | grep -v grep >/dev/null 2>&1; then
	xray_running=1
elif [ -x "$XRAY_BIN" ] && pidof "$(basename "$XRAY_BIN")" >/dev/null 2>&1; then
	xray_running=1
fi

if [ "$xray_running" -ne 1 ]; then
	logger -t "$NAME" "fw4 reload: Xray 未运行，跳过恢复透明代理规则"
	exit 0
fi

proxy_mode="$(uci -q get ${NAME}.global.proxy_mode)"
case "$proxy_mode" in
	tproxy|redirect)
		if "$TPROXY_SCRIPT" start >/dev/null 2>&1; then
			# tproxy.sh 内部幂等：已应用且参数未变时不会重建规则，避免 fw4 reload 抖动
			exit 0
		else
			logger -t "$NAME" "fw4 reload: 恢复 ${proxy_mode} 透明代理规则失败"
			exit 1
		fi
		;;
	*)
		"$TPROXY_SCRIPT" stop >/dev/null 2>&1 || true
		;;
esac

exit 0
