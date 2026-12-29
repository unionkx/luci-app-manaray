#!/bin/sh

# Dependency check for luci-app-manaray.
# Usage:
#   dep_check.sh check   - print missing deps (one per line) and exit 1 if missing
#   dep_check.sh install - try to install missing user-space deps (best effort)
#   dep_check.sh status  - print human-readable status

MODE="${1:-check}"

log() {
	logger -t manaray-dep -p daemon.notice "$*" 2>/dev/null || true
	echo "manaray-dep: $*" >&2
}

has_cmd() { command -v "$1" >/dev/null 2>&1; }

pkg_installed() {
	local pkg="$1"
	if has_cmd apk; then
		apk info -e "$pkg" >/dev/null 2>&1
	elif has_cmd opkg; then
		opkg status "$pkg" 2>/dev/null | grep -q '^Status: .*installed'
	else
		return 1
	fi
}

try_install_pkg() {
	local pkg="$1"
	if has_cmd apk; then
		apk update >/dev/null 2>&1 || true
		apk add "$pkg" >/dev/null 2>&1
	elif has_cmd opkg; then
		opkg update >/dev/null 2>&1 || true
		opkg install "$pkg" >/dev/null 2>&1
	else
		return 1
	fi
}

# user-space package deps (package_name:command_or_path_check)
# format: pkg|check_type|check_value
DEPS="
luci-base|pkg|luci-base
ucode|cmd|ucode
ucode-mod-fs|file|/usr/lib/ucode/fs.so
ucode-mod-uci|file|/usr/lib/ucode/uci.so
ucode-mod-ubus|file|/usr/lib/ucode/ubus.so
ip-full|cmd|ip
curl|cmd|curl
ca-bundle|pkg|ca-bundle
"

KMOD_DEPS="
kmod-nft-tproxy|module|nft_tproxy
kmod-nft-socket|module|nft_socket
"

check_one() {
	local pkg="$1" ctype="$2" cval="$3"
	case "$ctype" in
		cmd) has_cmd "$cval" ;;
		file) [ -e "$cval" ] ;;
		pkg) pkg_installed "$cval" ;;
		module)
			[ -d "/sys/module/$cval" ] && return 0
			grep -q "^${cval} " /proc/modules 2>/dev/null && return 0
			modinfo "$cval" >/dev/null 2>&1 && return 0
			return 1
			;;
		*) return 1 ;;
	esac
}

missing_user=0
missing_kmod=0
missing_list=""

while IFS='|' read -r pkg ctype cval; do
	[ -n "$pkg" ] || continue
	case "$pkg" in \#*) continue ;; esac
	if ! check_one "$pkg" "$ctype" "$cval"; then
		missing_user=1
		missing_list="${missing_list}${pkg}
"
		[ "$MODE" = "status" ] && echo "MISSING: $pkg"
		[ "$MODE" = "install" ] && {
			log "missing dependency: $pkg (trying to install)"
			if try_install_pkg "$pkg"; then
				log "installed: $pkg"
			else
				log "failed to install: $pkg"
			fi
		}
	fi
done <<EOF
$DEPS
EOF

while IFS='|' read -r pkg ctype cval; do
	[ -n "$pkg" ] || continue
	case "$pkg" in \#*) continue ;; esac
	if ! check_one "$pkg" "$ctype" "$cval"; then
		missing_kmod=1
		missing_list="${missing_list}${pkg}
"
		[ "$MODE" = "status" ] && echo "MISSING: $pkg (kernel module)"
		[ "$MODE" = "install" ] && {
			log "missing kernel module package: $pkg (trying to install)"
			if try_install_pkg "$pkg"; then
				log "installed: $pkg"
			else
				log "failed to install: $pkg (may require matching kernel/vermagic build)"
			fi
		}
	fi
done <<EOF
$KMOD_DEPS
EOF

if [ "$MODE" = "check" ]; then
	if [ -n "$missing_list" ]; then
		printf '%s' "$missing_list"
		exit 1
	fi
	exit 0
fi

if [ "$MODE" = "install" ]; then
	# re-check after install attempt
	$0 check >/tmp/manaray-dep-missing.txt 2>/dev/null
	rc=$?
	if [ $rc -ne 0 ]; then
		log "dependencies still missing after install attempt: $(tr '\n' ' ' </tmp/manaray-dep-missing.txt)"
	else
		log "all dependencies satisfied"
	fi
	rm -f /tmp/manaray-dep-missing.txt
	exit 0
fi

if [ "$MODE" = "status" ]; then
	[ "$missing_user" -eq 0 ] && [ "$missing_kmod" -eq 0 ] && echo "OK: all dependencies satisfied"
	exit 0
fi

echo "Usage: $0 {check|install|status}" >&2
exit 1
