# luci-app-manaray

## 安装

1. 准备环境：OpenWrt 25.12（`apk`），已安装系统 `xray-core`（本插件不包含 Xray 二进制）。
2. 将 APK 上传到路由器（如 `/tmp/`），执行：

```sh
apk update
apk add --allow-untrusted /tmp/luci-app-manaray_*.apk
```

安装完成后刷新 LuCI 页面（或重新登录 LuCI）。

## 开启

1. 在 LuCI 打开 `服务 -> ManaRay`。
2. 进入“分流规则”，先点击更新 GeoIP / GeoSite（首次安装时 `/usr/share/xray` 可能不存在，点击更新后会自动创建目录并下载数据）。
3. 进入“概览”，确认“当前节点”已选择（可先在“节点”页添加），然后开启“启用服务”并保存应用（或执行 `/etc/init.d/manaray start`）。

说明：默认分流模式为 `bypass_cn`，依赖 `geoip.dat` / `geosite.dat`；未更新 Geo 数据时可能导致配置校验失败、服务无法启动。

## 使用

1. 在“节点”页手动添加节点，并在“概览”页选择当前节点。
2. 在“概览”页设置代理模式（`tproxy` / `redirect` / `none`）与端口，按需保存并启动/重启服务。
3. 在“状态与日志”页查看运行状态、日志与诊断；如需停止服务，在“概览”关闭启用或执行 `/etc/init.d/manaray stop`。
