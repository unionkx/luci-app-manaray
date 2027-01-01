# luci-app-manaray

面向 OpenWrt 25.12 的 ManaRay（Xray）LuCI 管理插件。

## 1. 安装

前置条件：系统已安装 `xray-core`（本插件不捆绑、不覆盖 Xray 二进制）。

```sh
# 上传 APK 到路由器后安装（本地离线）
apk update
apk add --allow-untrusted --no-network /tmp/luci-app-manaray_*.apk
```

安装后插件默认**未启用**，不会自动启动，也不会自动接管流量。

## 2. 开启

1. 浏览器进入 LuCI：`服务 -> ManaRay`。
2. 在「概览」中勾选“启用服务”，按需选择代理模式（`none` / `tproxy` / `redirect`），保存并应用。
3. 点击“启动服务”（或“重启服务”）使配置生效。
4. 如需开机自启，SSH 执行一次：

```sh
/etc/init.d/manaray enable
```

说明：LuCI 页面中的“启动/重启”只会立即启动服务，不会自动设置开机自启。

## 3. 使用

1. **添加节点**：在「节点」页手动新增节点，或在「订阅」页添加订阅地址并更新（支持 vmess/vless/trojan/ss 分享链接）。
2. **选择节点**：在「节点」页将目标节点设为当前节点。
3. **更新 Geo 数据（首次使用建议）**：在「分流规则」页点击更新 GeoIP/GeoSite。`/usr/share/xray` 目录若不存在，点击更新时会自动创建；更新成功后会写入对应 `*.dat` 文件。
4. **设置分流**：在「分流规则」页选择模式（`bypass_cn` / `gfw` / `global`）并按需填写自定义规则，保存并应用。
5. **生效与检查**：回到「概览」执行启动/重启，在「状态与日志」查看运行状态、测试连通性与日志；需要彻底清理透明代理残留时可执行“紧急清理”或：

```sh
/usr/libexec/manaray/tproxy.sh stop
```
