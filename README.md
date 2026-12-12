# ASUS RT-AX82U + Tailscale

在 ASUS RT-AX82U V1（ARMv7）上运行 Tailscale 的轻量化部署记录。目标是不依赖 USB、Entware 或 Koolshare/Bifrost 插件，将程序状态与自定义脚本保存在 JFFS。

> 项目状态：实机运行验证中。当前仓库先固化已确认的架构、参数和运维说明。路由器当前生效的脚本正文尚待从设备同步；不会用摘要猜写脚本冒充实机版本。

## 已验证环境

- 设备：ASUS RT-AX82U V1
- 固件：GNUton G 版 Merlin 3004.388.11_1-gnuton1
- 架构：ARMv7
- Tailscale：1.106.4
- Commit：495fc46e0376ace00c2c941cafd9d43a7be01e73
- 内核记录：4.1.52
- 二进制由维护者自行构建和部署，本仓库不分发二进制。

## 网络拓扑

- LAN：192.168.50.0/24；路由器 192.168.50.1
- 旁路由：192.168.50.3
- WAN：PPPoE，接口 ppp0
- LAN bridge：br0
- Tailscale 接口：tailscale0

## 设计目标

1. 宣告家庭子网 192.168.50.0/24。
2. 宣告 Exit Node。
3. 远端 IPv4 Exit Node 流量经 tailscale0 入站后，策略路由到旁路由 192.168.50.3。
4. 远端 IPv6 Exit Node 流量进入路由器后由独立策略路由表明确拒绝，避免转发到 WAN。
5. 不接受其他节点宣告的路由，不让 Tailscale 接管路由器 DNS。
6. 关闭 Tailscale 内置 subnet SNAT，使用自定义 SNAT 将 Tailscale 地址转换为 192.168.50.1。

## 目录

- scripts/：从路由器同步的启动、守护进程、路由规则及管理脚本。
- docs/：网络设计、安装、路由与排障记录。

脚本目录在完成实机同步前可能不完整，请以 scripts/README.md 的说明为准。

## 安全

- 不要提交 tailscaled.state、登录密钥、授权 URL、设备密钥、个人访问令牌或含认证信息的日志。
- 不提交 Tailscale 二进制文件。
- 本仓库为公开仓库，提交前检查脚本、日志和配置中的个人信息。
- 修改前备份路由器现行脚本。策略路由和防火墙配置错误可能导致远程失联。

## 文档

- [网络设计](docs/network-design.md)
- [安装与启动](docs/installation.md)
- [策略路由与防火墙](docs/firewall-routing.md)
- [故障排查与验证](docs/troubleshooting.md)
- [脚本同步说明](scripts/README.md)

本项目是针对上述设备、固件和网络拓扑的个人实机配置记录，不保证可直接用于其他型号或固件。