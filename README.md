# luci-app-manaray

面向 **OpenWrt 25.12** 的轻量级 **Xray 管理插件**，基于现代 OpenWrt 官方技术栈：**LuCI JS + ucode + Shell (`procd`) + `fw4` (`nftables` TPROXY)**。

参考纯命令行部署方案（`VMess + GFWList 分流 + TPROXY 透明代理 + 开机自启`）封装，无需手动编辑 JSON 或 `nftables`。

## 功能特性

- **开启 / 关闭**：总开关、重启、开机自启（`procd` 托管、配置预检、崩溃自动拉起）
- **单 / 多节点手动配置**：支持 `VMess` / `VLESS` / `Trojan` / `Shadowsocks`；传输层支持 `TCP` / `WS` / `gRPC` / `HTTPUpgrade`；安全层支持 `None` / `TLS` / `REALITY`；一键切换当前启用节点
- **订阅导入**：支持 Base64 / 明文订阅（`vmess://` / `vless://` / `trojan://` / `ss://`），按订阅源更新节点，不会误删手动添加的节点
- **透明代理 TPROXY（`fw4` / `nftables`）**：自动管理 `inet manaray_tproxy`、`fwmark 0x1`、策略路由表 `100`、出站防回环 `mark 255`（`0xff`）、IPv4/IPv6 与 `fw4 reload` 钩子
- **分流规则**：
  - 默认 `gfw` 模式：`geoip:private` 直连 → `geosite:gfw` 走代理 → 其余默认直连
  - 支持 `global`（全局代理，可选绕过 `geosite:cn` / `geoip:cn`）与 `all`（仅私有 IP 直连）
  - 支持自定义直连/代理/拦截域名与 IP 列表
- **状态与日志**：实时显示 Xray 进程与版本、TPROXY/策略路由状态、规则库检查、SOCKS5 连通性测速、`config.json` 校验错误及 `logread` 日志

## OpenWrt 25.12 依赖

```sh
apk update
apk add xray-core kmod-nft-tproxy kmod-nft-socket ip-full curl ucode ucode-mod-fs ucode-mod-uci ucode-mod-ubus
```

请确保 `/usr/share/xray/` 下存在 `geosite.dat` 和 `geoip.dat`（用于 GFWList / CN 分流）。

## 快速部署（开发测试，免编译）

因为本插件是纯 JS + ucode + Shell，**零编译、跨架构通用**：

```sh
# 1. 将 root/ 和 htdocs/ 内容复制到路由器根目录
scp -r root/* root@<router-ip>:/
scp -r htdocs/* root@<router-ip>:/www/

# 2. 赋予执行权限并初始化
ssh root@<router-ip> "sh /etc/uci-defaults/40_luci-manaray"
```

完成后刷新 LuCI 网页，在 **服务 → ManaRay** 中配置节点并启用。

## 编译进 OpenWrt 25.12

> 本仓库目前为**私有仓库**，在编译机上克隆前请先配置 SSH 密钥或 GitHub 访问凭据。

### 方式 A：Buildroot 源码编译进固件

1. 进入 OpenWrt 25.12 源码根目录，安装/更新 feeds：

```sh
./scripts/feeds update -a
./scripts/feeds install -a
```

2. 将本仓库放入 `package/` 目录：

```sh
# 二选一：HTTPS 或 SSH
git clone https://github.com/unionkx/luci-app-manaray.git package/luci-app-manaray
# git clone git@github.com:unionkx/luci-app-manaray.git package/luci-app-manaray
```

3. 打开配置菜单并选中插件：

```sh
make menuconfig
```

路径：`LuCI` → `3. Applications` → `luci-app-manaray`：
- 按 **`Y`**（显示 `<*>`）：直接**编译进固件镜像**（刷机后自带）
- 按 **`M`**（显示 `<M>`）：编译为独立 **`.apk` 安装包**

*(插件 `Makefile` 已声明依赖 `luci-base`、`ucode`、`ucode-mod-fs`、`ucode-mod-uci`、`ucode-mod-ubus`、`xray-core`、`kmod-nft-tproxy`、`kmod-nft-socket`、`ip-full`、`curl`，选中后会自动带入；若菜单中未出现 `xray-core`，请确认 `packages` feed 已更新安装。)*

4. 开始编译：

```sh
# 编译整个固件（包含本插件）
make -j$(nproc) V=s

# 仅单独编译本插件（输出 .apk）
make package/luci-app-manaray/compile V=s
```

5. 产物位置：
   - 固件镜像：`bin/targets/<target>/<subtarget>/`
   - 单独安装包：`bin/packages/<arch>/base/` 或 `bin/packages/<arch>/luci/`（`luci-app-manaray-*.apk`）

### 方式 B：使用 OpenWrt 25.12 SDK 仅编译 `.apk` 包

1. 下载并解压对应架构的 OpenWrt 25.12 SDK，进入 SDK 目录后更新 feeds：

```sh
./scripts/feeds update packages luci
./scripts/feeds install -a -p luci
./scripts/feeds install xray-core curl ip-full
```

2. 将本仓库放入 SDK 的 `package/` 目录：

```sh
git clone https://github.com/unionkx/luci-app-manaray.git package/luci-app-manaray
```

3. 生成默认配置并编译单包：

```sh
make defconfig
make package/luci-app-manaray/compile V=s
```

4. 上传生成的 `.apk` 到路由器并安装：

```sh
scp bin/packages/*/base/luci-app-manaray-*.apk root@<router-ip>:/tmp/
ssh root@<router-ip> "apk add --allow-untrusted /tmp/luci-app-manaray-*.apk"
```

> 若使用在线镜像源，如因依赖签名或自定义包提示不可信，按实际 `apk` 提示确认即可。

### 方式 C：在 `feeds.conf.default` 中集成（可选）

如果习惯用自定义 feed 管理多个插件，可将本仓库放在某个本地目录或单独 feed 仓库后，在 `feeds.conf.default` 中添加：

```text
src-link manaray /path/to/your/feed-dir
```

然后执行：

```sh
./scripts/feeds update manaray
./scripts/feeds install luci-app-manaray
```

*(后续更新代码只需在 `package/luci-app-manaray` 中 `git pull`，再重新执行 `make package/luci-app-manaray/compile V=s` 或整包编译。)*

## 目录结构

```text
luci-app-manaray/
├── Makefile
├── htdocs/luci-static/resources/view/manaray/
│   ├── overview.js      # 概览与基本设置
│   ├── nodes.js         # 节点管理
│   ├── subscribe.js     # 订阅导入
│   ├── rules.js         # 分流规则
│   └── log.js           # 状态与日志
└── root/
    ├── etc/
    │   ├── config/manaray
    │   ├── init.d/manaray
    │   └── uci-defaults/40_luci-manaray
    └── usr/
        ├── libexec/manaray/
        │   ├── gen_config.uc   # 生成 /var/etc/manaray/config.json
        │   ├── sub_update.uc   # 拉取并解析订阅
        │   ├── tproxy.sh       # 管理 nftables TPROXY 与策略路由
        │   └── fw4-hook.sh     # fw4 reload 自动恢复钩子
        └── share/
            ├── luci/menu.d/luci-app-manaray.json
            └── rpcd/
                ├── acl.d/luci-app-manaray.json
                └── ucode/manaray
```

## 注意事项

1. **关闭 Flow Offloading**：软件/硬件流量卸载可能导致转发包绕过 `mangle/prerouting`，使透明代理失效。
2. **首次验证**：启用后建议先点“测试连通性”（经 `127.0.0.1:10808` SOCKS5 测试），确认节点本身正常再排查 TPROXY。
3. **运行时配置**：生成的 `config.json` 与 `tproxy.nft` 位于 `/var/etc/manaray/`（内存盘），不频繁写入 Flash。
