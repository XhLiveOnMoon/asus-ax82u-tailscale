# 网络设计

## 设备与地址

| 项目 | 当前值 |
|---|---|
| 路由器 | ASUS RT-AX82U V1 |
| 固件 | GNUton G Merlin 3004.388.11_1-gnuton1 |
| LAN bridge / 地址 | br0 / 192.168.50.1 |
| LAN 网段 | 192.168.50.0/24 |
| 旁路由及 DNS | 192.168.50.3 |
| WAN | PPPoE，ppp0 |
| Tailscale 接口 | tailscale0 |
| 自定义路由表 | 1000 |
| 自定义策略规则优先级 | 5105 |

## Tailscale 节点配置

路由器通过 CLI wrapper 固定以下参数：

~~~sh
--hostname=rt-ax82u
--advertise-routes=192.168.50.0/24
--advertise-exit-node
--accept-routes=false
--accept-dns=false
--snat-subnet-routes=false
~~~

Exit Node 会同时宣告 IPv4 和 IPv6 默认路由。保留 IPv6 默认路由宣告，是为了让远端 IPv6 流量进入节点后由本机策略路由明确拒绝，而不是让客户端绕过该节点。

`--accept-dns=false` 只表示 AX82U 自身不接受 Tailnet 下发的 DNS 设置；它不妨碍 iPhone 等远端客户端使用 Tailnet DNS。

## 远端 IPv4 Exit Node 流量

预期路径：

远端客户端 → Tailscale 隧道 → `tailscale0` → 策略规则（`iif tailscale0 lookup 1000`）→ IPv4 table 1000 默认路由 → 旁路由 `192.168.50.3` → 互联网。

IPv4 table 1000：

~~~text
default via 192.168.50.3 dev br0
192.168.50.0/24 dev br0 scope link
~~~

路由器对来自 Tailscale 地址段 `100.64.0.0/10`、从 `br0` 发出的流量执行自定义 SNAT，源地址转换为 `192.168.50.1`。旁路由因此看到的源地址是路由器 LAN 地址。

## 远端 IPv6 Exit Node 流量

IPv6 入站流量同样先匹配 tailscale0 的策略规则，但 IPv6 table 1000 中配置：

~~~text
unreachable default dev lo metric 1024
~~~

这会明确拒绝该路由路径。IPv6 主路由表仍可能存在 PPPoE WAN 默认路由，这是路由器自身 IPv6 联网所需，不代表 Tailscale 入站流量会走 WAN。最终防泄漏效果以远端客户端实测为准。

## DNS 设计与 Tailnet 后台设置

本方案让远端客户端的 DNS 查询交给旁路由 `192.168.50.3`，使 DNS 解析与旁路由的直连/代理分流策略保持一致。

Tailnet 管理后台的 DNS 设置：

| 设置 | 值 | 作用 |
|---|---|---|
| Global nameservers | `192.168.50.3` | 指定统一 DNS 服务器 |
| Override DNS servers | **开启** | 强制客户端使用 Tailnet 配置的 DNS，而不是继续优先使用当前网络的本地 DNS |
| 该 nameserver 的 Use with exit node | **开启** | 使用 Exit Node 时仍采用此 DNS 服务器 |

远端 iPhone 的 Tailscale 设置：

- `Use Tailscale DNS`：开启。
- 使用 AX82U 作为 Exit Node。
- iPhone 必须保持允许 Tailscale DNS 设置生效；仅填写 Global nameserver 并不足以保证所有查询都交给该服务器。

### DNS 数据路径

iPhone → Tailscale 隧道 → AX82U `tailscale0` → IPv4 策略路由表 1000 → `192.168.50.3:53`。

DNS 请求从 AX82U 的 `br0` 发往旁路由时，命中自定义 SNAT，旁路由看到的来源地址为 `192.168.50.1`。旁路由应监听并允许来自该地址的 UDP/TCP 53 请求。

### 为什么必须启用 Override

实机测试中，Global nameserver 已配置为 `192.168.50.3`、iPhone 的 `Use Tailscale DNS` 已开启，但关闭 `Override DNS servers` 时 YouTube 无法正常访问。开启 Override 后恢复正常。

原因在于这几个设置的职责不同：客户端允许采用 Tailnet DNS，不等于强制替换设备当前网络的 DNS；Override 才负责强制使用 Tailnet 配置的 nameserver。若 DNS 查询仍走当前网络的本地 DNS，就可能绕过旁路由的 DNS 解析/分流逻辑，造成域名解析与实际代理出口不一致。

注意：`Override DNS servers` 是 Tailnet 级设置，会影响启用了 Tailscale DNS 的其他设备，不只 iPhone。若不希望影响其他设备，应评估 Tailnet 内其他客户端的 DNS 需求后再启用。

## 运行目录

- 程序目录：`/jffs/tailscale/`
- 状态文件：`/jffs/.tailscale/tailscaled.state`
- Socket：`/var/run/tailscale/tailscaled.sock`
- 脚本目录：`/jffs/scripts/`
- tailscaled 端口：UDP 41641

状态文件包含设备身份和认证材料，严禁提交到公开仓库。
