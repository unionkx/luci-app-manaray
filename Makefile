include $(TOPDIR)/rules.mk

LUCI_TITLE:=LuCI support for ManaRay (Xray management)
LUCI_DEPENDS:=+luci-base +ucode +ucode-mod-fs +ucode-mod-uci +ucode-mod-ubus +ip-full +kmod-nft-tproxy +kmod-nft-socket +curl +ca-bundle
LUCI_PKGARCH:=all

PKG_NAME:=luci-app-manaray
PKG_VERSION:=2701020230ice2
PKG_RELEASE:=1
PKG_LICENSE:=Apache-2.0
PKG_MAINTAINER:=unionkx

include $(TOPDIR)/feeds/luci/luci.mk

# call BuildPackage - OpenWrt buildroot signature



