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

## 使用 OpenWrt SDK / Buildroot 打包

将本仓库放到 OpenWrt Feeds 的 `package/luci-app-manaray`，然后在 `menuconfig` 中选中：

```text
LuCI -> 3. Applications -> luci-app-manaray
```

执行编译即可生成 `.apk`（OpenWrt 25.12）或 `.ipk` 安装包。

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
