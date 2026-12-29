# SPDX-License-Identifier: MIT

include $(TOPDIR)/rules.mk

PKG_NAME:=luci-app-manaray
PKG_VERSION:=261230
PKG_RELEASE:=1

LUCI_TITLE:=LuCI support for ManaRay (lightweight Xray TPROXY manager)
LUCI_DESCRIPTION:=Lightweight LuCI JS + ucode interface for managing Xray with fw4/nftables TPROXY on OpenWrt 25.12.
LUCI_DEPENDS:=+luci-base +ucode +ucode-mod-fs +ucode-mod-uci +ucode-mod-ubus +ip-full +curl +ca-bundle
# Runtime requirements (install on target): kmod-nft-tproxy kmod-nft-socket (and preinstalled Xray binary).
# Kernel modules are intentionally not hard-required in package deps (kernel/vermagic-specific), but are checked at install/start.
LUCI_PKGARCH:=all

PKG_LICENSE:=MIT

include $(TOPDIR)/feeds/luci/luci.mk

# call BuildPackage - OpenWrt buildroot signature
