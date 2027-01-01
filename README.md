# luci-app-manaray

面向 **OpenWrt 25.12** 稳定分支（`apk` + `fw4/nftables` + `procd` + `ucode` + LuCI JS）的轻量 Xray 管理插件，菜单位于 **服务 → ManaRay**。

## 基线与约束

- **Xray 基线**：锁定 OpenWrt 25.12 官方仓库默认 **Xray-core v26.11.9**（默认路径 `/usr/bin/xray`），`gen_config.uc` 输出扁平 `settings` 格式（VMess/VLESS/Trojan/Shadowsocks 的 `address`/`port`/用户字段直接写在 `settings` 下），该格式在 Xray 26.11.9 即被接受（已实测四协议 `xray run -test` 通过），且是 Xray ≥ 26.12.22 唯一接受的格式；嵌套 `vnext`/`servers` 在 26.12.22 被彻底移除。
- **非侵入式**：不捆绑、不覆盖用户已有的 Xray 二进制或包管理器维护的 Geo 文件。
- **单一事实源**：透明代理接管由 `global.proxy_mode`（`tproxy` / `redirect`）决定，开启服务后一并生效。
- **安全脱敏**：日志与 RPC 返回不回显 UUID、密码或订阅 URL；仓库禁止提交真实凭据。

## 核心页面

- **概览**（`overview.js`）：服务状态、当前节点切换、代理端口/DNS/日志级别与分流模式入口。
- **节点**（`nodes.js`）：`GridSection` 表格 + 弹窗标签页（协议参数 / 传输与安全），支持 VMess / VLESS / Trojan / Shadowsocks 与 TLS / REALITY。
- **订阅**（`subscribe.js`）：支持 Base64 / 明文分享链接导入，按 `sub_id` 隔离更新与清空，不误删手动节点。
- **分流规则**（`rules.js`）：`gfw`（GFWList，基于 `geosite:gfw`）/ `bypass_cn` / `global` 模式、自定义规则列表与 Geo 更新；Geo 数据源使用 `v2rayA dist-v2ray-rules-dat`（GeoIP+GeoSite，含 `gfw` 分类）。
  - 注意：GFWList 模式依赖 `geosite.dat` 中的 `gfw` 分类，请在“分流规则 -> Geo 数据更新”中更新 GeoSite。
- **状态与日志**（`log.js`）：诊断摘要、已脱敏配置摘要、`gen.err`、`test.log` 与服务/Xray 日志查看、复制与连通性测试。

## 编译进官方 OpenWrt 25.12

### 方式一：集成到 OpenWrt 25.12 源码树编译固件

1. **拉取 OpenWrt 25.12 源码与 feeds**
   ```sh
   git clone -b openwrt-25.12 --single-branch https://github.com/openwrt/openwrt.git
   cd openwrt
   ./scripts/feeds update -a
   ./scripts/feeds install -a
   ```

2. **放入 `luci-app-manaray` 插件**
   ```sh
   git clone https://github.com/unionkx/manaray.git package/luci-app-manaray
   ```

3. **在 `menuconfig` 中勾选插件与运行依赖**
   ```sh
   make menuconfig
   ```
   勾选以下条目（建议全部选为 `[*]` 内置进固件）：
   - `LuCI` → `3. Applications` → `luci-app-manaray`
   - `Network` → `Web Servers/Proxies` → `xray-core`（官方仓库默认 v26.11.9）
   - `Kernel modules` → `Netfilter Extensions` → `kmod-nft-tproxy`、`kmod-nft-socket`（使用 TPROXY 透明代理时必需）

4. **开始编译**
   ```sh
   make -j$(nproc) V=s
   ```

### 方式二：使用 OpenWrt 25.12 SDK 单独编译 `.apk`

```sh
cd openwrt-sdk-25.12.*
./scripts/feeds update luci
./scripts/feeds install -a -p luci
git clone https://github.com/unionkx/manaray.git package/luci-app-manaray
make defconfig
echo "CONFIG_PACKAGE_luci-app-manaray=m" >> .config
make defconfig
make package/luci-app-manaray/compile V=s
```

## 安装

将 APK 上传到路由器（例如 `/tmp/`），然后安装：

```sh
apk update
apk add --allow-untrusted /tmp/manaray.apk
```

> 文件名可按实际发布包替换（例如 `/tmp/luci-app-manaray_2612311938ice2-r1_all.apk`）。安装后会自动执行初始化（权限/uci-defaults/rpcd reload）。

## 安装后自检

```sh
/usr/libexec/manaray/dep_check.sh
```

检查 Xray、nftables/ip/kmod 等依赖是否满足（TPROXY 模式需要 `kmod-nft-tproxy` 等内核模块）。

## 启用与启动

开启插件开关：

```sh
uci set manaray.global.enabled=1
uci commit manaray
```

开机自启（rc.d）：

```sh
/etc/init.d/manaray enable
```

立即启动：

```sh
/etc/init.d/manaray restart
```

关闭插件开关（不启用）：

```sh
uci set manaray.global.enabled=0
uci commit manaray
```

如需立即停止服务：

```sh
/etc/init.d/manaray stop
```

## LuCI 使用

- 浏览器打开 OpenWrt LuCI：`服务 -> ManaRay`
- 在「概览」选择当前节点、设置代理模式（`tproxy`/`redirect`）与端口/DNS
- 在「节点」添加/编辑节点（VMess/VLESS/Trojan/Shadowsocks）
- 在「订阅」添加订阅地址并更新
- 在「分流规则」调整模式与 Geo 数据
- 在「状态与日志」查看运行状态、日志与诊断

> 升级后若页面显示异常，清理浏览器缓存或 LuCI 缓存（`rm -f /tmp/luci-indexcache* /tmp/luci-modulecache/*`）后重试。

## 排障提示

- 使用 `tproxy` 时，请在防火墙中关闭软件/硬件 Flow Offloading，避免绕过 nftables 钩子。
- 配置生成先写入 `/var/etc/manaray/config.json.tmp` 并通过 `xray run -test` 后原子替换；失败时保留旧配置并写入 `/var/etc/manaray/gen.err`。
- 若需彻底清理透明代理残留，执行 `/usr/libexec/manaray/tproxy.sh stop`。
