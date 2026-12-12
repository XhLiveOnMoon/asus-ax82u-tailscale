# 网络设计

## 设备与地址
| 项目 | 当前值 |
|---|---|
| 路由器 | ASUS RT-AX82U V1 |
| 固件 | GNUton G Merlin 3004.388.11_1-gnuton1 |
| LAN bridge | br0 |
| 路由器 LAN 地址 | 192.168.50.1/24 |
| LAN 网段 | 192.168.50.0/24 |
| 旁路由 | 192.168.50.3 |
| WAN | PPPoE，ppp0 |
| Tailscale 接口 | tailscale0 |
| 自定义路由表 | 1000 |
| 自定义策略规则优先级 | 5105 |

## 远端 IPv4 Exit Node 流量
预期路径：远端客户端 → Tailscale 隧道 → tailscale0 → 策略规则（iif tailscale0 lookup 1000）→ IPv4 table 1000 默认路由 → 192.168.50.3 旁路由 → 互联网。

路由器对来自 Tailscale 地址段 100.64.0.0/10、从 br0 发出的流量执行自定义 SNAT，源地址转换为 192.168.50.1。旁路由因此看到的源地址是路由器 LAN 地址。

## 远端 IPv6 Exit Node 流量
IPv6 入站流量同样先匹配 tailscale0 的策略规则，但 table 1000 中配置 unreachable default dev lo metric 1024，明确拒绝该路由路径。

IPv6 主路由表仍可能存在 PPPoE WAN 默认路由，这是路由器自身 IPv6 联网所需，不代表 Tailscale 入站流量会走 WAN。最终防泄漏效果必须从远端客户端实测。

## Tailscale 参数
固定配置意图如下：
```sh
--hostname=rt-ax82u
--advertise-routes=192.168.50.0/24
--advertise-exit-node
--accept-routes=false
--accept-dns=false
--snat-subnet-routes=false
```

Exit Node 会同时宣告 IPv4 和 IPv6 默认路由。保留 IPv6 默认路由宣告，是为了让远端 IPv6 流量进入节点后由本机策略路由明确拒绝。

## 运行目录
- 程序目录：/jffs/tailscale/
- 状态文件：/jffs/.tailscale/tailscaled.state
- Socket：/var/run/tailscale/tailscaled.sock
- 脚本目录：/jffs/scripts/
- tailscaled 端口：41641

状态文件包含设备身份和认证材料，严禁提交到公开仓库。