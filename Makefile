# SPDX-License-Identifier: MIT

include $(TOPDIR)/rules.mk

PKG_NAME:=luci-app-manaray
PKG_VERSION:=2026.12.30
PKG_RELEASE:=1

LUCI_TITLE:=LuCI support for ManaRay (lightweight Xray TPROXY manager)
LUCI_DESCRIPTION:=Lightweight LuCI JS + ucode interface for managing Xray with fw4/nftables TPROXY on OpenWrt 25.12.
LUCI_DEPENDS:=+luci-base +ucode +ucode-mod-fs +ucode-mod-uci +ucode-mod-ubus +kmod-nft-tproxy +kmod-nft-socket +ip-full +curl
# Note: Xray binary is expected to be preinstalled (e.g. Xray-core v26.11.9). Do not force-bind package name to avoid overwriting custom builds.
LUCI_PKGARCH:=all

PKG_LICENSE:=MIT

include $(TOPDIR)/feeds/luci/luci.mk

# call BuildPackage - OpenWrt buildroot signature
