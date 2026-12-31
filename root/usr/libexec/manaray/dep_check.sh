#!/bin/sh

NAME="manaray"
XRAY_BIN="$(uci -q get ${NAME}.global.xray_bin)"
[ -z "$XRAY_BIN" ] && XRAY_BIN="/usr/bin/xray"
ASSET_DIR="$(uci -q get ${NAME}.global.asset_dir)"
[ -z "$ASSET_DIR" ] && ASSET_DIR="/usr/share/xray"
PROXY_MODE="$(uci -q get ${NAME}.global.proxy_mode)"
[ -z "$PROXY_MODE" ] && PROXY_MODE="tproxy"

MISSING_REQUIRED=0
MISSING_OPTIONAL=0

say_ok()   { printf '[OK]   %s\n' "$1"; }
say_warn() { printf '[WARN] %s\n' "$1"; MISSING_OPTIONAL=$((MISSING_OPTIONAL + 1)); }
say_err()  { printf '[ERR]  %s\n' "$1"; MISSING_REQUIRED=$((MISSING_REQUIRED + 1)); }

if command -v apk >/dev/null 2>&1; then
	say_ok "包管理器: apk"
elif command -v opkg >/dev/null 2>&1; then
	say_warn "包管理器: opkg（目标基线为 OpenWrt 25.12 apk）"
else
	say_err "未检测到 apk/opkg"
fi

if command -v fw4 >/dev/null 2>&1 && command -v nft >/dev/null 2>&1; then
	say_ok "防火墙: fw4 / nftables"
else
	say_err "缺少 fw4 或 nft"
fi

for bin in ucode ip curl; do
	if command -v "$bin" >/dev/null 2>&1; then
		say_ok "命令可用: $bin"
	elif [ "$bin" = "curl" ] && command -v uclient-fetch >/dev/null 2>&1; then
		say_warn "未检测到 curl，已回退 uclient-fetch"
	else
		say_err "缺少必要命令: $bin"
	fi
done

if [ -x "$XRAY_BIN" ]; then
	VER="$("$XRAY_BIN" version 2>/dev/null | head -n 1)"
	say_ok "Xray 可执行: $XRAY_BIN (${VER:-未知版本})"
else
	say_err "未找到可执行 Xray 二进制: $XRAY_BIN（请通过 apk 安装官方 xray-core）"
fi

if [ -s "${ASSET_DIR}/geoip.dat" ] && [ -s "${ASSET_DIR}/geosite.dat" ]; then
	say_ok "Geo 数据完整: $ASSET_DIR"
elif [ -s "/usr/share/v2ray/geoip.dat" ] && [ -s "/usr/share/v2ray/geosite.dat" ]; then
	say_warn "主目录缺少 Geo 文件，检测到只读兼容目录 /usr/share/v2ray"
else
	say_warn "Geo 数据不完整（目录: $ASSET_DIR），请在「分流规则」页执行更新"
fi

if [ "$PROXY_MODE" = "tproxy" ]; then
	for mod in nft_tproxy nft_socket; do
		if [ -d "/sys/module/${mod}" ] || grep -q "^${mod} " /proc/modules 2>/dev/null; then
			say_ok "内核模块已加载: $mod"
		else
			case "$mod" in
				nft_tproxy) say_warn "内核模块未加载: $mod（TPROXY 可能需要 kmod-nft-tproxy）" ;;
				nft_socket) say_warn "内核模块未加载: $mod（TPROXY 可能需要 kmod-nft-socket）" ;;
				*) say_warn "内核模块未加载: $mod" ;;
			esac
		fi
	done
fi

if [ "$(uci -q get firewall.@defaults[0].flow_offloading)" = "1" ] || \
   [ "$(uci -q get firewall.@defaults[0].flow_offloading_hw)" = "1" ]; then
	say_warn "检测到防火墙启用了 Flow Offloading，可能绕过透明代理钩子"
fi

printf '汇总: 必要缺失=%d, 告警/可选缺失=%d\n' "$MISSING_REQUIRED" "$MISSING_OPTIONAL"
[ "$MISSING_REQUIRED" -eq 0 ]
