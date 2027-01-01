include $(TOPDIR)/rules.mk

LUCI_TITLE:=LuCI support for ManaRay (Xray management)
LUCI_DEPENDS:=+luci-base +rpcd +ucode +ucode-mod-fs +ucode-mod-uci +ucode-mod-ubus +ip-full +kmod-nft-tproxy +kmod-nft-socket +curl +ca-bundle
LUCI_PKGARCH:=all

PKG_NAME:=luci-app-manaray
PKG_VERSION:=2701012318ice
PKG_RELEASE:=1
PKG_LICENSE:=Apache-2.0
PKG_MAINTAINER:=unionkx

define Package/$(PKG_NAME)/postinst
#!/bin/sh
[ -n "$${IPKG_INSTROOT}" ] && exit 0
chmod 755 /etc/init.d/manaray 2>/dev/null || true
chmod 755 /usr/libexec/manaray/tproxy.sh /usr/libexec/manaray/fw4-hook.sh /usr/libexec/manaray/dep_check.sh 2>/dev/null || true
chmod 755 /usr/libexec/manaray/gen_config.uc /usr/libexec/manaray/sub_update.uc /usr/libexec/manaray/geo_update.uc 2>/dev/null || true
chmod 755 /usr/share/rpcd/ucode/manaray /etc/hotplug.d/firewall/99-manaray 2>/dev/null || true
exit 0
endef

include $(TOPDIR)/feeds/luci/luci.mk

# call BuildPackage - OpenWrt buildroot signature






















