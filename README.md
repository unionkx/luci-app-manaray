# luci-app-manaray

面向 **OpenWrt 25.12** 稳定分支（`apk` + `fw4/nftables` + `procd` + `ucode` + LuCI JS）的轻量 Xray 管理插件，菜单位于 **服务 → ManaRay**。

## 基线与约束

- **Xray 基线**：锁定 OpenWrt 25.12 官方仓库默认 **Xray-core v26.11.9**（默认路径 `/usr/bin/xray`），`gen_config.uc` 继续输出 `vnext/servers` 嵌套结构；暂不迁移至 v26.12.22+ 扁平 `settings`。**注意**：v26.12+ 已移除嵌套格式，feed 升级 `xray-core` 前必须先完成扁平格式迁移，禁止直接升级内核包。
- **非侵入式**：不捆绑、不覆盖用户已有的 Xray 二进制或包管理器维护的 Geo 文件；默认 `enabled=0`，安装后不自动启用/不自动接管流量。
- **单一事实源**：透明代理接管由 `global.proxy_mode`（`none` / `tproxy` / `redirect`）决定；`enabled=1` 时随服务启动一并生效。
- **安全脱敏**：日志与 RPC 返回不回显 UUID、密码或订阅 URL；仓库禁止提交真实凭据。
- **版本号规则**：`yymmddhhmm` + `ice`（示例：`2612311939ice`；按实际时间命名，Tag/Release 同名）。

## 核心页面

- **概览**（`overview.js`）：服务状态、连通性测试/启停/重启；基本设置（启用、当前节点、代理模式 `none/tproxy/redirect`、IPv6、LAN 接口、端口、DNS）；高级设置（Xray 路径、Geo 目录、日志级别、mark/路由表）；分流模式入口。
- **节点**（`nodes.js`）：`GridSection` 表格 + 弹窗标签页（协议参数 / 传输层 / TLS/REALITY 安全层），支持 VMess / VLESS / Trojan / Shadowsocks 与 TLS / REALITY，可设为当前节点。
- **订阅**（`subscribe.js`）：支持 Base64 / 明文分享链接导入（vmess/vless/trojan/ss），按 `sub_id` 隔离更新与清空，不误删手动节点；列表中订阅 URL 脱敏显示。
- **分流规则**（`rules.js`）：`bypass_cn` / `gfw`（`geosite:gfw` + 自定义代理列表，其余直连）/ `global` 模式、自定义直连/代理域名与 IP、拦截域名与 IP 列表（DynamicList）以及 Geo 更新（唯一源为 v2rayA 分发的 Loyalsoldier 数据，GeoIP/GeoSite 均支持；更新经 sha256 与 `xray run -test` 校验后原子替换）。
- **状态与日志**（`log.js`）：诊断摘要、已脱敏配置摘要、`gen.err`、`test.log` 与服务/Xray 日志查看、复制、连通性测试、重启、紧急清理。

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
./scripts/feeds install -p luci luci-base
git clone https://github.com/unionkx/manaray.git package/luci-app-manaray
make defconfig
echo "CONFIG_PACKAGE_luci-app-manaray=m" >> .config
make defconfig
make package/luci-app-manaray/compile V=s
```

## 安装与使用

### 1) 安装（SSH）

```sh
apk update
apk add --allow-untrusted /tmp/manaray.apk
```

> 前置条件：环境须已安装官方 `xray-core` v26.11.9 与 Geo 数据文件（`asset_dir` 或 `/usr/share/v2ray`）；插件不依赖 `v2ray-geoip/v2ray-geosite`，也不得把 `xray-core` 升到 v26.12+。

> 若本地离线安装时出现远端 `packages.adb` 获取失败，可改用：
> `apk add --allow-untrusted --no-network /tmp/manaray.apk`

### 2) 自检

```sh
/usr/libexec/manaray/dep_check.sh
```

### 3) 开启插件开关

```sh
uci set manaray.global.enabled=1
uci commit manaray
```

### 4) 开机自启（rc.d）

```sh
/etc/init.d/manaray enable
```

### 5) 立即启动

```sh
/etc/init.d/manaray restart
```

### LuCI 页面操作（推荐日常使用）

- 进入 **服务 → ManaRay**。
- 在“概览”中勾选“启用服务”，配置节点/代理模式等后保存并应用。
- 点击“启动服务 / 重启服务”即可生效。
- 注意：LuCI 启动按钮会立即启动服务，但**不会自动设置开机自启**；首次安装后如需开机自启，请在 SSH 执行一次 `/etc/init.d/manaray enable`。

## 排障提示

- 使用 `tproxy` 时，请在防火墙中关闭软件/硬件 Flow Offloading，避免绕过 nftables 钩子。
- 配置生成先写入 `/var/etc/manaray/config.tmp.json` 并通过 `xray run -test` 后原子替换（权限 0600）；失败时保留旧配置并写入 `/var/etc/manaray/gen.err`。
- 若需彻底清理透明代理残留，执行 `/usr/libexec/manaray/tproxy.sh stop`；也可在“状态与日志”页使用“紧急清理”。
