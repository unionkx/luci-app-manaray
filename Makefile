# SPDX-License-Identifier: MIT

include $(TOPDIR)/rules.mk

PKG_NAME:=luci-app-manaray
PKG_VERSION:=2026.12.30
PKG_RELEASE:=1

LUCI_TITLE:=LuCI support for ManaRay (lightweight Xray TPROXY manager)
LUCI_DESCRIPTION:=Lightweight LuCI JS + ucode interface for managing Xray with fw4/nftables TPROXY on OpenWrt 25.12.
LUCI_DEPENDS:=+luci-base +ucode +ucode-mod-fs +ucode-mod-uci +ucode-mod-ubus +ip-full +curl
# Runtime requirements (install on target): kmod-nft-tproxy kmod-nft-socket (and preinstalled Xray binary, e.g. v26.11.9).
# Kernel modules are intentionally not hard-required in package build deps to keep SDK APK builds lightweight.
LUCI_PKGARCH:=all

PKG_LICENSE:=MIT

include $(TOPDIR)/feeds/luci/luci.mk

# call BuildPackage - OpenWrt buildroot signature
