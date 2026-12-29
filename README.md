# luci-app-manaray

面向 **OpenWrt 25.12** 的轻量级 Xray 管理插件。插件使用 LuCI JS、ucode、ash/procd、fw4/nftables TPROXY 和策略路由，提供节点、订阅、分流规则、透明代理和运行状态管理界面。

> 项目不捆绑 Xray 二进制。插件会优先使用 UCI 中的 `manaray.global.xray_bin`，找不到时回退到 `/usr/bin/xray` 和 `/usr/local/bin/xray`，不会覆盖路由器已有的 Xray 安装。

## 功能

- LuCI `服务 → ManaRay`：概览、节点、订阅、分流规则、状态与日志
- 手动管理 `VMess`、`VLESS`、`Trojan`、`Shadowsocks`
- 支持 `TCP`、`WS`、`gRPC`、`HTTPUpgrade`
- 支持 `None`、`TLS`、`REALITY`
- 导入 Base64 或明文订阅：`vmess://`、`vless://`、`trojan://`、`ss://`
- 按订阅源更新节点，不删除手动节点
- 一键切换当前节点
- 使用 `inet manaray_tproxy` 管理 IPv4/IPv6 TPROXY
- 默认策略路由表为 `100`，TPROXY mark 为 `0x1`
- 出站防回环 mark 默认为 `255`（`0xff`）
- 支持自定义域名、IP/CIDR 的直连、代理和拦截规则
- 启动前使用 `xray run -test -c` 校验配置
- 使用 `procd` 执行启停、重启、开机自启和崩溃拉起
- `fw4 reload` 后恢复透明代理运行规则

## 分流模式

| 模式 | 行为 |
|---|---|
| `gfw` | 私有地址直连；`geosite:gfw` 走代理；其他流量直连 |
| `global` | 全局代理；可选绕过 `geosite:cn` 和 `geoip:cn` |
| `all` | 除私有地址外全部走代理 |

## 环境要求

- OpenWrt 25.12 或兼容的 `apk` / `fw4` / `nftables` 环境
- 已安装或预编译 Xray
- `LuCI`、`ucode`、`ucode-mod-fs`、`ucode-mod-uci`、`ucode-mod-ubus`
- `kmod-nft-tproxy`、`kmod-nft-socket`、`ip-full`、`curl`
- Geo 数据目录中存在 `geoip.dat` 和 `geosite.dat`

默认 Geo 数据目录：`/usr/share/xray`

安装基础依赖：

```sh
apk update
apk add luci-base ucode ucode-mod-fs ucode-mod-uci ucode-mod-ubus \
  kmod-nft-tproxy kmod-nft-socket ip-full curl
```

Xray 可以使用路由器已有的二进制，或由用户自行安装对应包。插件不会强制替换目标机上的 Xray 版本。

## 安装

### 方法一：安装 GitHub Release 中的 APK

在路由器上下载对应包并安装：

```sh
scp luci-app-manaray-*.apk root@<router-ip>:/tmp/
ssh root@<router-ip> "apk add --allow-untrusted /tmp/luci-app-manaray-*.apk"
```

如果使用已签名或带可信密钥的包仓库，可省略 `--allow-untrusted`。

### 方法二：直接复制开发文件

适合开发和快速测试，不需要编译包：

```sh
scp -r root/* root@<router-ip>:/
scp -r htdocs/* root@<router-ip>:/www/
ssh root@<router-ip> "chmod +x /etc/init.d/manaray /etc/uci-defaults/40_luci-manaray; /etc/uci-defaults/40_luci-manaray"
```

复制完成后清理浏览器缓存并刷新 LuCI 页面，菜单应位于：

```text
服务 → ManaRay
```

子页面：概览、节点、订阅、分流规则、状态与日志。

### 方法三：编译进 OpenWrt 固件

在 OpenWrt 25.12 源码根目录：

```sh
./scripts/feeds update -a
./scripts/feeds install -a
git clone https://github.com/unionkx/luci-app-manaray.git package/luci-app-manaray
make menuconfig
```

在菜单中选择：

```text
LuCI → 3. Applications → luci-app-manaray
```

- `Y`：编译进固件
- `M`：编译为独立 APK

然后执行：

```sh
make -j"$(nproc)" V=s
# 或只编译插件
make package/luci-app-manaray/compile V=s
```

编译产物通常位于：

```text
bin/targets/<target>/<subtarget>/
bin/packages/<architecture>/base/
bin/packages/<architecture>/luci/
```

### 方法四：使用 OpenWrt 25.12 SDK

在 SDK 根目录更新 feeds 并放入插件源码：

```sh
./scripts/feeds update luci
./scripts/feeds install luci-base
mkdir -p package/luci-app-manaray
git clone https://github.com/unionkx/luci-app-manaray.git package/luci-app-manaray
make defconfig
make package/luci-app-manaray/compile V=s
```

查找并安装产物：

```sh
find bin/packages -type f -name 'luci-app-manaray*.apk'
scp bin/packages/*/*/luci-app-manaray-*.apk root@<router-ip>:/tmp/
```

## 初始化配置

插件默认禁用。首次使用：

1. 在 `服务 → ManaRay → 节点` 中添加节点，或导入订阅。
2. 在概览页选择当前节点。
3. 根据网络环境确认 TPROXY、IPv6 和 LAN 接口配置。
4. 保存并应用。
5. 启用 ManaRay。

主要 UCI 配置位于：

```text
/etc/config/manaray
```

关键设置：

```uci
config global 'global'
    option enabled '1'
    option current_node 'cfgXXXXXXXX'
    option xray_bin '/usr/bin/xray'
    option enable_tproxy '1'
    option ipv6_proxy '1'
    option lan_ifname 'br-lan'
    option socks_port '10808'
    option tproxy_port '10809'
    option tproxy_mark '0x1'
    option route_table '100'
    option outbound_mark '255'
    option asset_dir '/usr/share/xray'

config rules 'rules'
    option mode 'gfw'
```

## 服务管理

```sh
/etc/init.d/manaray start
/etc/init.d/manaray stop
/etc/init.d/manaray restart
/etc/init.d/manaray reload
/etc/init.d/manaray enable
/etc/init.d/manaray disable
```

启动流程：

1. 加载 UCI 配置。
2. 探测 Xray 二进制。
3. 生成临时配置。
4. 执行 `xray run -test -c`。
5. 校验通过后替换运行配置并启动 `procd` 实例。
6. 校验失败时保留现有可用运行状态。

## 状态与排错

查看 Xray 和插件日志：

```sh
logread -e manaray
logread -e xray
```

查看完整运行时配置和校验日志：

```sh
tail -n 100 /var/etc/manaray/gen.err
tail -n 100 /var/etc/manaray/test.log
cat /var/etc/manaray/config.json
```

检查 Xray：

```sh
which xray
xray version
XRAY_LOCATION_ASSET=/usr/share/xray xray run -test -c /var/etc/manaray/config.json
```

检查本地 SOCKS5：

```sh
curl --proxy socks5h://127.0.0.1:10808 -I https://www.google.com
```

检查透明代理：

```sh
nft list table inet manaray_tproxy
ip rule
ip route show table 100
ip -6 rule
ip -6 route show table 100
```

检查防火墙配置是否被意外修改：

```sh
uci changes firewall
```

正常重启后，除首次补充 fw4 include 外，`uci changes firewall` 通常应为空。

## 紧急恢复

如果透明代理影响联网，先停止插件并删除运行时 TPROXY：

```sh
/etc/init.d/manaray stop
nft delete table inet manaray_tproxy 2>/dev/null || true
ip rule del fwmark 0x1 lookup 100 2>/dev/null || true
ip -6 rule del fwmark 0x1 lookup 100 2>/dev/null || true
ip route flush table 100 2>/dev/null || true
ip -6 route flush table 100 2>/dev/null || true
```

彻底移除插件及 fw4 include：

```sh
/etc/init.d/manaray cleanup
```

## 注意事项

- 必须关闭软/硬件 Flow Offloading，否则透明代理可能绕过预期的 `mangle/prerouting` 钩子。
- IPv6 代理需要路由器防火墙和上游链路支持；不支持时可关闭 `ipv6_proxy`。
- 私有地址、链路本地地址、组播和部分保留网段会绕过代理。
- Xray 配置、订阅 URL 和节点凭据可能包含敏感信息，不要在截图、日志或公开 Issue 中泄露。
- 仓库应只提交占位配置和示例节点，不提交真实订阅地址、UUID、密码或密钥。
- `/var/etc/manaray/` 中的运行时文件位于内存盘，重启后由插件重新生成。

## GitHub Actions

仓库包含 `.github/workflows/release-apk.yml`。工作流会：

- 下载 OpenWrt 25.12 SDK
- 编译 `luci-app-manaray` APK
- 创建或更新 GitHub Release
- 上传生成的 `.apk` 或兼容包产物

触发方式：

- 推送符合版本格式的 tag：`2026.12.30` 或 `v2026.12.30`
- 在 GitHub Actions 页面手动运行 `Build & Release APK`

手动运行时可填写 Release/tag 名称。

## 项目结构

```text
luci-app-manaray/
├── .github/workflows/release-apk.yml
├── Makefile
├── README.md
├── htdocs/luci-static/resources/view/manaray/
│   ├── overview.js
│   ├── nodes.js
│   ├── subscribe.js
│   ├── rules.js
│   └── log.js
└── root/
    ├── etc/
    │   ├── config/manaray
    │   ├── init.d/manaray
    │   └── uci-defaults/40_luci-manaray
    └── usr/
        ├── libexec/manaray/
        │   ├── gen_config.uc
        │   ├── sub_update.uc
        │   ├── tproxy.sh
        │   └── fw4-hook.sh
        └── share/
            ├── luci/menu.d/luci-app-manaray.json
            └── rpcd/
                ├── acl.d/luci-app-manaray.json
                └── ucode/manaray
