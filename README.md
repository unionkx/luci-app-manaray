# luci-app-manaray

面向 **OpenWrt 25.12** 稳定分支（`apk` + `fw4/nftables` + `procd` + `ucode` + LuCI JS）的轻量 Xray 管理插件，菜单位于 **服务 → ManaRay**。

## 基线与约束

- **Xray 基线**：锁定 OpenWrt 25.12 官方仓库默认 **Xray-core v26.11.9**（默认路径 `/usr/bin/xray`），`gen_config.uc` 继续输出 `vnext/servers` 嵌套结构；暂不迁移至 v26.12.22+ 扁平 `settings`。
- **非侵入式**：不捆绑、不覆盖用户已有的 Xray 二进制或包管理器维护的 Geo 文件。
- **单一事实源**：透明代理接管由 `global.proxy_mode`（`tproxy` / `redirect`）决定，开启服务后一并生效。
- **安全脱敏**：日志与 RPC 返回不回显 UUID、密码或订阅 URL；仓库禁止提交真实凭据。

## 核心页面

- **概览**（`overview.js`）：服务状态、当前节点切换、代理端口/DNS/日志级别与分流模式入口。
- **节点**（`nodes.js`）：`GridSection` 表格 + 弹窗标签页（协议参数 / 传输与安全），支持 VMess / VLESS / Trojan / Shadowsocks 与 TLS / REALITY。
- **订阅**（`subscribe.js`）：支持 Base64 / 明文分享链接导入，按 `sub_id` 隔离更新与清空，不误删手动节点。
- **分流规则**（`rules.js`）：`gfw` / `bypass_cn` / `global` 模式、自定义规则列表与 Geo 更新（`domain-list-community` 仅支持 GeoSite）。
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
   git clone https://github.com/unionkx/luci-app-manaray.git package/luci-app-manaray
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
git clone https://github.com/unionkx/luci-app-manaray.git package/luci-app-manaray
make defconfig
echo "CONFIG_PACKAGE_luci-app-manaray=m" >> .config
make defconfig
make package/luci-app-manaray/compile V=s
```

## 安装与自检

```sh
/usr/libexec/manaray/dep_check.sh
apk update
apk add --allow-untrusted /tmp/luci-app-manaray-*.apk
/etc/init.d/manaray enable
/etc/init.d/manaray restart
```

## 排障提示

- 使用 `tproxy` 时，请在防火墙中关闭软件/硬件 Flow Offloading，避免绕过 nftables 钩子。
- 配置生成先写入 `/var/etc/manaray/config.json.tmp` 并通过 `xray run -test` 后原子替换；失败时保留旧配置并写入 `/var/etc/manaray/gen.err`。
- 若需彻底清理透明代理残留，执行 `/usr/libexec/manaray/tproxy.sh stop`。

## 精修说明（v2.0.5）

- `overview.js` 增加轮询并发保护（`pollBusy`），避免弱网或 RPC 慢时请求堆积。
- `rules.js` 增加 `geo_source` 切换联动，实时禁用/启用「更新 GeoIP」按钮。
- `rpcd/ucode/manaray` 封装 `safe_commit()` 统一检查 UCI 提交结果。

- **CI 构建源（v2.0.6）**：改用 `https://github.com/openwrt/openwrt`（`openwrt-25.12` 分支）浅克隆并编译 `tools/toolchain` 与 `luci-app-manaray`，绕开官方 SDK 归档下载卡死。

- **纯 GitHub 源（v2.0.7）**：移除国内镜像，Workflow 与 feeds 统一使用 `github.com/openwrt/*`。

- **全量复审与清理（v2.0.8）**：清理 `nodes.js` / `subscribe.js` 未使用辅助函数，补齐 `log.js` 样式注入、`tproxy.sh` 命令兜底与 `feeds.conf.default` 正则替换。

- **安全默认与非侵入（v2.0.9）**：初始 `enabled=0`、`geo_auto_update=0`、`ipv6_proxy=0`，首次安装/重启不自动启用服务、不改写 `crontab`、不清理本机已有网络规则；`rules` 预填常用直连/代理/拦截基础列表。

- **CI 容错与手动分支覆盖（v2.0.10）**：`release-apk.yml` 支持 `openwrt_ref` 输入，克隆失败自动回退默认分支，并增强 `feeds` 更新容错。

- **工作流 YAML 语法修复（v2.0.11）**：修正 `release-apk.yml` 中 `.config` heredoc 缩进与结束标记，消除 GitHub Actions 解析报错。

- **构建缓存（v2.0.12）**：在 `release-apk.yml` 中接入 `actions/cache@v4`，缓存 `dl` 与 `staging_dir` 工具链目录，缩短后续编译耗时。

- **缓存分层（v2.0.13）**：将 `release-apk.yml` 中的 `actions/cache@v4` 拆分为独立的 `dl` 与 `toolchain/staging_dir` 两个步骤，避免互相挤占与连带失效。

- **锁定 x86_64 目标（v2.0.14）**：工作流与产物命名明确锁定 `x86_64`（`CONFIG_TARGET_x86_64=y`、`CONFIG_USE_APK=y`），确保编译链路与 APK 包针对 x86_64 平台。

- **补齐内核准备与编译（v2.0.15）**：在 `release-apk.yml` 的 `Build APK package` 之前加入 `target/linux/prepare` 与 `target/linux/compile`，解决 `linux-6.12.x/.config` 与 `modules.builtin` 缺失导致的构建中断。

- **升级 GitHub Actions（v2.0.16）**：将工作流中的 `actions/checkout` 升至 `v6`、`actions/cache` 升至 `v5`、`actions/upload-artifact` 升至 `v7`，全面适配 Node.js 24 运行时并消除弃用警告。

- **工作流细节收口（v2.0.17）**：将 `actions/download-artifact` 对齐至 `v7`；`.config` 写入改为 `echo` 组合块并使用 `${PKG_NAME}` 动态变量，避免硬编码包名与 heredoc 缩进隐患。

- **升级 `actions/checkout`（v2.0.18）**：将工作流中的 `actions/checkout` 升至 `v7`（已检索确认的较新主版本）；`actions/cache@v5`、`actions/upload-artifact@v7`、`actions/download-artifact@v7` 保持已核实版本，避免盲目改写未确认 tag。

- **GitHub Actions 规范加固（v2.0.19）**：最小权限拆分（顶层 `contents: read`，仅 `release` job 授予 `contents: write`）、新增 `concurrency` 防并发重复构建、修复 `release_tag` 潜在脚本注入（改为 `env` 传参）、修正 `sha256sums.txt` 路径为相对文件名并防止重复哈希自身，补齐各 job `timeout-minutes`。
