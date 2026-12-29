# luci-app-manaray

面向 **OpenWrt 25.12** 的轻量级 Xray 管理插件。插件使用 LuCI JS、ucode、ash/procd、fw4/nftables TPROXY 和策略路由，提供节点、订阅、分流规则、透明代理和运行状态管理界面。

> 项目不捆绑 Xray 二进制。插件会优先使用 UCI 中的 `manaray.global.xray_bin`，找不到时回退到 `/usr/bin/xray` 和 `/usr/local/bin/xray`，不会覆盖路由器已有的 Xray 安装。

## 功能

- LuCI 页面：`服务 → ManaRay`
  - **概览**：服务状态（运行状态/透明代理/当前节点/Geo 资源/节点数）、SOCKS5 连通性测试、重启服务；基础设置（启用、当前节点、透明代理开关/模式/IPv6、LAN 接口、SOCKS5/监听端口、出站防回环 mark、DNS、Xray 路径、规则目录、日志级别）；GeoIP/GeoSite 更新
  - **节点**：手动添加/编辑/删除/排序节点，一键切换当前节点
  - **订阅**：管理订阅地址，支持更新单个订阅或全部启用订阅，清理订阅导入节点，显示节点数与最近更新时间
  - **分流规则**：分流模式、自定义直连/代理/拦截域名与 IP/CIDR、Geo 数据源选择、GeoIP/GeoSite 手动更新、每周自动更新开关（配置项）
  - **状态与日志**：运行诊断、日志标签页（ManaRay/Xray/配置校验）、刷新、SOCKS5 测试、重启服务
- 节点协议：`VMess`、`VLESS`、`Trojan`、`Shadowsocks`
- 传输方式：`TCP`、`WebSocket (ws)`、`gRPC`、`HTTPUpgrade`
- 安全层：`None`、`TLS`、`REALITY`
- 订阅导入：支持 Base64 或明文订阅中的 `vmess://`、`vless://`、`trojan://`、`ss://` 链接；按订阅源更新节点，不删除手动节点
- 透明代理：支持 `TPROXY`（TCP/UDP）与 `REDIRECT`（仅 TCP）两种接管方式；TPROXY 模式支持 IPv4/IPv6（可单独关闭 IPv6）
- 策略路由：默认路由表 `100`，TPROXY mark `0x1`，出站防回环 mark `255`（`0xff`）
- 配置安全：启动前生成临时配置并执行 `xray run -test -c` 校验；校验失败时保留已有可用运行配置
- 服务管理：`procd` 启停/重启/开机自启/崩溃拉起；`fw4 reload` 后自动恢复透明代理规则
- Geo 数据：支持从 `Xray-rules-dat` 或 `domain-list-community` 更新（`domain-list-community` 仅提供 GeoSite）

## 分流模式

| 模式（UCI 值） | 页面名称 | 行为 |
|---|---|---|
| `gfw` | GFWList 模式 | 私有地址直连；`geosite:gfw` 走代理；其他流量直连 |
| `bypass_cn` | 绕过大陆白名单（推荐） | 私有地址直连；`geosite:cn` / `geoip:cn` 直连；其他流量走代理 |
| `global` | 全局代理模式 | 私有地址直连；其余流量全部走代理 |

说明：
- 私有地址 / 保留地址始终绕过代理（由 nftables 集合与 Xray 路由规则共同保证）。
- 自定义规则优先级高于模式默认规则（阻断 > 自定义直连 > 自定义代理 > 模式规则）。

## 环境要求

- OpenWrt 25.12 或兼容的 `apk` / `fw4` / `nftables` / `procd` 环境
- 已安装可用的 Xray 二进制（x86_64 示例：`v26.11.9`，以实际路由器架构为准）
- LuCI / 运行依赖：`luci-base`、`ucode`、`ucode-mod-fs`、`ucode-mod-uci`、`ucode-mod-ubus`、`ip-full`、`curl`
- 内核/网络能力：`kmod-nft-tproxy`、`kmod-nft-socket`（透明代理必需）
- Geo 数据文件：`geoip.dat`、`geosite.dat`（默认目录 `/usr/share/xray`）

安装基础依赖（示例）：

```sh
apk update
apk add luci-base ucode ucode-mod-fs ucode-mod-uci ucode-mod-ubus \
  kmod-nft-tproxy kmod-nft-socket ip-full curl
```

## 安装

### 方法一：安装 GitHub Release 中的 APK

在路由器上下载对应包并安装：

```sh
scp luci-app-manaray-*.apk root@<router-ip>:/tmp/
ssh root@<router-ip> "apk add --allow-untrusted /tmp/luci-app-manaray-*.apk"
```

如果使用已签名或带可信密钥的包仓库，可省略 `--allow-untrusted`。

### 方法二：编译进 OpenWrt 固件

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

### 方法三：使用 OpenWrt 25.12 SDK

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

插件默认禁用。首次使用建议流程：

1. 安装 Xray，并确认二进制路径（默认 `/usr/bin/xray`）。
2. 准备 `geoip.dat` / `geosite.dat`（或在“分流规则”页更新 Geo 数据）。
3. 在 `服务 → ManaRay → 节点` 中添加节点，或在“订阅”页导入订阅并更新。
4. 在“概览”页选择当前节点，按需开启“启用透明代理”、确认 LAN 接口/端口/DNS/IPv6 设置。
5. 保存并应用后，启用 ManaRay（概览页开关）并在“状态与日志”页确认运行状态。

主要 UCI 配置位于：

```text
/etc/config/manaray
```

关键设置示例（与当前默认配置一致）：

```uci
config global 'global'
	option enabled '0'
	option current_node ''
	option xray_bin '/usr/bin/xray'
	option enable_transparent '1'
	option enable_tproxy '1'
	option proxy_mode 'tproxy'
	option ipv6_proxy '1'
	option lan_ifname 'br-lan'
	option socks_port '10808'
	option tproxy_port '10809'
	option tproxy_mark '0x1'
	option route_table '100'
	option outbound_mark '255'
	option asset_dir '/usr/share/xray'
	option loglevel 'warning'
	option dns_foreign '1.1.1.1'
	option dns_domestic '223.5.5.5'

config rules 'rules'
	option mode 'gfw'
	option geo_source 'xray-rules-dat'
	option geo_auto_update '0'
	option geo_auto_interval 'weekly'
	list direct_domain ''
	list direct_ip ''
	list proxy_domain ''
	list proxy_ip ''
	list block_domain ''
```

说明：
- `enable_transparent` 为透明代理主开关（概览页）；`enable_tproxy` 保留兼容旧配置。
- 透明代理模式支持 `tproxy`（TCP/UDP）和 `redirect`（仅 TCP，IPv6 不启用）。

## 服务管理

```sh
/etc/init.d/manaray start
/etc/init.d/manaray stop
/etc/init.d/manaray restart
/etc/init.d/manaray reload
/etc/init.d/manaray enable
/etc/init.d/manaray disable
```

启动流程（按当前脚本行为）：

1. 读取 UCI 配置。
2. 探测 Xray 二进制（优先 `xray_bin`，回退 `/usr/bin/xray`、`/usr/local/bin/xray`）。
3. 生成临时配置到 `/var/etc/manaray/config.json.tmp`。
4. 执行 `xray run -test -c` 校验配置。
5. 校验通过后替换运行配置并启动 `procd` 实例。
6. 若启用透明代理，则确保 fw4 include 存在并应用 TPROXY；否则清理 TPROXY 与 fw4 include。

## 状态与排错

查看日志：

```sh
logread -e manaray
logread -e xray
```

查看运行时配置与校验输出：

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

检查透明代理（nftables / 策略路由）：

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

如果透明代理影响联网，先停止插件并删除运行时 TPROXY 规则/路由：

```sh
/etc/init.d/manaray stop
nft delete table inet manaray_tproxy 2>/dev/null || true
ip rule del fwmark 0x1 lookup 100 2>/dev/null || true
ip -6 rule del fwmark 0x1 lookup 100 2>/dev/null || true
ip route flush table 100 2>/dev/null || true
ip -6 route flush table 100 2>/dev/null || true
```

彻底移除插件运行时状态及 fw4 include：

```sh
/etc/init.d/manaray cleanup
```

## 注意事项

- 必须关闭软/硬件 Flow Offloading，否则透明代理可能绕过预期的 `mangle/prerouting` 钩子。
- IPv6 代理需要路由器防火墙和上游链路支持；不支持时可在“概览”页关闭 IPv6 透明代理。
- 私有地址、链路本地地址、组播和部分保留网段会绕过代理。
- Xray 配置、订阅 URL 和节点凭据可能包含敏感信息，不要在截图、日志或公开 Issue 中泄露。
- 仓库应只提交占位配置和示例节点，不提交真实订阅地址、UUID、密码或密钥。
- `/var/etc/manaray/` 中的运行时文件位于内存盘，重启后由插件重新生成。

## GitHub Actions

仓库包含 `.github/workflows/release-apk.yml`。工作流会：

- 下载 OpenWrt 25.12 SDK（x86/64）
- 校验 shell/JSON 基础语法
- 编译 `luci-app-manaray` 包
- 创建或更新 GitHub Release 并上传 `.apk`（或兼容包产物）

触发方式：

- 推送符合版本格式的 tag：`2026.12.30` 或 `v2026.12.30`
- 在 GitHub Actions 页面手动运行 `Build & Release APK`（可填写版本/tag）

## 项目结构

```text
luci-app-manaray/
├── .github/workflows/release-apk.yml
├── Makefile
├── README.md
├── htdocs/luci-static/resources/view/manaray/
│   ├── overview.js      # 概览 / 基础设置 / 透明代理设置
│   ├── nodes.js         # 节点管理
│   ├── subscribe.js     # 订阅管理
│   ├── rules.js         # 分流规则 / Geo 更新
│   └── log.js           # 状态与日志
└── root/
    ├── etc/
    │   ├── config/manaray
    │   ├── init.d/manaray
    │   └── uci-defaults/40_luci-manaray
    └── usr/
        ├── libexec/manaray/
        │   ├── gen_config.uc
        │   ├── sub_update.uc
        │   ├── geo_update.uc
        │   ├── tproxy.sh
        │   └── fw4-hook.sh
        └── share/
            ├── luci/menu.d/luci-app-manaray.json
            └── rpcd/
                ├── acl.d/luci-app-manaray.json
                └── ucode/manaray
```
