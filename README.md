# luci-app-manaray

面向 **OpenWrt 25.12** 的轻量级 Xray 管理插件（LuCI JS + ucode + procd + fw4/nftables），用于节点管理、订阅导入、分流规则和透明代理。

> 不捆绑 Xray 二进制。插件优先使用 `manaray.global.xray_bin`，找不到时回退 `/usr/bin/xray`、`/usr/local/bin/xray`。

## 功能

- 页面：`服务 → ManaRay`（概览 / 节点 / 订阅 / 分流规则 / 状态与日志）
- 节点：`VMess` / `VLESS` / `Trojan` / `Shadowsocks`，支持 `TCP` / `WS` / `gRPC` / `HTTPUpgrade`，安全层 `None` / `TLS` / `REALITY`
- 订阅：导入 Base64 或明文 `vmess://` `vless://` `trojan://` `ss://`，按订阅源更新/清空，不删除手动节点
- 透明代理：可单独开关；支持 `TPROXY`（TCP/UDP，支持 IPv4/IPv6）或 `REDIRECT`（仅 TCP）；默认路由表 `100`、mark `0x1`、出站防回环 mark `255`。关闭透明代理时可仅保留本地 SOCKS5。
- 分流：内置 `gfw` / `bypass_cn` / `global` 模式，支持自定义直连/代理/拦截域名与 IP/CIDR
- 规则数据：支持 GeoIP/GeoSite 更新（`xray-rules-dat` / `domain-list-community`；其中 `domain-list-community` 仅提供 GeoSite）
- 安全与运维：启动前 `xray run -test` 校验配置，失败保留旧配置；procd 管理进程；fw4 reload 后恢复规则；支持 GeoIP/GeoSite 手动/自动更新

## 分流模式

| 模式 | 行为 |
|---|---|
| `gfw` | 私有地址直连；`geosite:gfw` 走代理；其余直连 |
| `bypass_cn` | 私有地址直连；`geosite:cn` / `geoip:cn` 直连；其余走代理 |
| `global` | 私有地址直连；其余全部走代理 |

> 私有/保留地址始终绕过；自定义规则优先（拦截 > 直连 > 代理 > 模式规则）。

## 环境要求

- OpenWrt 25.12（`apk` / `fw4` / `nftables` / `procd`）
- 已安装 Xray 二进制
- 依赖：`luci-base ucode ucode-mod-fs ucode-mod-uci ucode-mod-ubus ip-full curl ca-bundle`
- 透明代理内核模块：`kmod-nft-tproxy kmod-nft-socket`（内核/vermagic 相关，建议由固件/内核源匹配安装）
- Geo 数据：`/usr/share/xray`（或 `/usr/share/v2ray`）下的 `geoip.dat`、`geosite.dat`

**Xray 版本基线**：本插件当前基于 Xray-core v26.11.9（OpenWrt 25.12 官方仓库）配置格式（`vnext/servers`），暂不迁移到 v26.12.22+ 的扁平 `settings` 格式。

```sh
apk update
apk add luci-base ucode ucode-mod-fs ucode-mod-uci ucode-mod-ubus kmod-nft-tproxy kmod-nft-socket ip-full curl ca-bundle
```

> 安装后 `uci-defaults` 会尝试检查/安装缺失依赖（`/usr/libexec/manaray/dep_check.sh install`）；内核模块若不匹配需手动处理。

## 安装

### Release APK

```sh
scp luci-app-manaray-*.apk root@<router-ip>:/tmp/
ssh root@<router-ip> "apk add --allow-untrusted /tmp/luci-app-manaray-*.apk"
```

### OpenWrt 25.12 源码 / SDK

```sh
git clone https://github.com/unionkx/luci-app-manaray.git package/luci-app-manaray
make defconfig
make package/luci-app-manaray/compile V=s
```

编译产物一般在 `bin/packages/*/*/luci-app-manaray-*.apk`。

## 快速使用

1. 安装 Xray，并准备 `geoip.dat` / `geosite.dat`。
2. 在“节点”或“订阅”页添加/导入节点。
3. 在“概览”页选择当前节点，按需开启“启用透明代理”（TPROXY/REDIRECT）并确认 LAN 接口与端口；如仅需本地代理，可关闭透明代理仅使用 SOCKS5。
4. 保存并启用 ManaRay，在“状态与日志”页确认运行状态。

主要配置文件：`/etc/config/manaray`（运行时生成文件在 `/var/etc/manaray/`，重启后重建）。

## 常用命令

```sh
/etc/init.d/manaray start|stop|restart|reload|enable|disable
/etc/init.d/manaray cleanup

logread -e manaray
logread -e xray

nft list table inet manaray_tproxy
ip rule; ip route show table 100
curl --proxy socks5h://127.0.0.1:10808 -I https://www.google.com
```

## 紧急恢复

```sh
/etc/init.d/manaray stop
nft delete table inet manaray_tproxy 2>/dev/null || true
ip rule del fwmark 0x1 lookup 100 2>/dev/null || true
ip -6 rule del fwmark 0x1 lookup 100 2>/dev/null || true
ip route flush table 100 2>/dev/null || true
ip -6 route flush table 100 2>/dev/null || true
# 彻底移除 fw4 include：
/etc/init.d/manaray cleanup
```

## 注意事项

- 使用透明代理时请关闭软/硬件 Flow Offloading。
- `REDIRECT` 仅支持 TCP，不承诺 UDP/IPv6。
- `domain-list-community` 更新源仅提供 GeoSite（`dlc.dat`）；GeoIP 请使用 `xray-rules-dat`。
- 当前项目按 **Xray-core v26.11.9** 基线验证/使用；升级 Xray 版本前请先用 `xray run -test -c /var/etc/manaray/config.json` 验证配置兼容性。
- 订阅 URL、UUID、密码等为敏感信息，不要提交到仓库或公开日志/截图。
- 本仓库仅提交占位配置，不包含真实节点凭据。
