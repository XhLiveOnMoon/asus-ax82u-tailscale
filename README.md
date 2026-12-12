# ASUS RT-AX82U + Tailscale

在 ASUS RT-AX82U V1（ARMv7）上运行轻量化 Tailscale 的实机配置与维护记录。方案不依赖 USB、Entware 或 Koolshare/Bifrost；程序、状态和自定义脚本保存在 JFFS。

> 项目状态：六份脚本已部署到设备，完成 Shell 语法检查、完整重启、WAN 网线插拔恢复，以及 iPhone 蜂窝网络下的子网访问、IPv4 Exit Node、旁路由分流和 DNS 实测。

## 已验证环境

- 设备：ASUS RT-AX82U V1
- 固件：GNUton G Merlin 3004.388.11_1-gnuton1
- 架构：ARMv7；内核 4.1.52
- Tailscale：1.106.4
- Commit：495fc46e0376ace00c2c941cafd9d43a7be01e73
- 二进制由维护者自行构建和部署，本仓库不分发二进制。
- 本方案未验证 RT-AX82U V2 或其他固件。

## 网络拓扑

| 项目 | 配置 |
|---|---|
| LAN | 192.168.50.0/24，接口 br0 |
| 路由器 LAN 地址 | 192.168.50.1 |
| 旁路由及 DNS | 192.168.50.3 |
| WAN | PPPoE，接口 ppp0 |
| Tailscale 接口 | tailscale0 |
| 自定义路由表 / 优先级 | 1000 / 5105 |

## 核心设计

1. 宣告家庭子网 `192.168.50.0/24` 和 Exit Node。
2. 远端 IPv4 Exit Node 流量经 `tailscale0` 入站，策略路由到旁路由 `192.168.50.3`，由旁路由执行直连/代理分流。
3. 远端 IPv6 Exit Node 流量通过独立策略路由表的 `unreachable default` 明确拒绝，不转发到 WAN。
4. 不接受其他节点宣告的路由，不让路由器自身接管 Tailnet DNS。
5. 关闭 Tailscale 内置 subnet SNAT，使用自定义 SNAT 将 Tailscale 地址转换为 `192.168.50.1`。
6. Tailnet 客户端 DNS 使用旁路由 `192.168.50.3`；后台启用 `Override DNS servers` 和该 DNS 的 `Use with exit node`，客户端启用 Tailscale DNS。

详细配置与数据路径见 [网络设计](docs/network-design.md)。

## 仓库结构

- `scripts/`：六份路由器启动、守护进程、路由规则及管理脚本。
- `docs/`：网络设计、安装、路由/防火墙和故障排查。

## 安全与维护

- 不要提交 `tailscaled.state`、登录密钥、授权 URL、设备密钥、个人访问令牌或含认证信息的日志。
- 不提交 Tailscale 二进制文件。
- 本仓库为公开仓库，提交前检查脚本、日志和配置中的个人信息。
- 修改前备份路由器现行脚本。策略路由和防火墙配置错误可能导致远程失联。
- 当前实机验证针对上述设备、固件和网络拓扑；更换固件、内核、接口或旁路由地址后必须重新验证。

## 文档

- [网络设计](docs/network-design.md)
- [安装与启动](docs/installation.md)
- [策略路由与防火墙](docs/firewall-routing.md)
- [故障排查与验证](docs/troubleshooting.md)
