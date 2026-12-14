# 策略路由与防火墙

## 自定义策略路由

| 参数 | 值 |
|---|---|
| 路由表 | 1000 |
| 规则优先级 | 5105 |
| 入接口 | tailscale0 |
| LAN 接口 | br0 |
| IPv4 下一跳 | 192.168.50.3 |

核心规则：

~~~text
5105: from all iif tailscale0 lookup 1000

IPv4 table 1000:
default via 192.168.50.3 dev br0
192.168.50.0/24 dev br0 scope link

IPv6 table 1000:
unreachable default dev lo metric 1024
~~~

5105 优先级高于 Tailscale 自动创建的 5210/5230/5250/5270 规则，因此来自 `tailscale0` 的流量先查询 table 1000。

## 路由器 Web 管理页面（IPv4 INPUT）

远端设备通过 Tailscale 访问 AX82U 本机 Web 管理页面时，流量进入路由器的 INPUT 链，不经过 FORWARD。实测原规则只单独放行了 `tailscale0` 的 TCP 22；Web 服务 HTTP 端口 80 未放行，后续固件规则会丢弃该新建连接。

项目的 `scripts/ts-rules.sh` 在 `ensure_input_rules()` 中确保以下规则存在：

~~~sh
iptables -I INPUT 1 -i tailscale0 -p tcp --dport 80 -j ACCEPT
~~~

该规则仅允许从 Tailscale 接口进入的 IPv4 TCP 80 访问路由器本机 HTTP 管理页面，不开放 WAN 接口，也不放行其他接口。规则由脚本记录所有权，`clean` 时只删除本脚本管理的规则。开机启动、NAT 重建及 watchdog 通过 `ts-rules.sh check` 自动恢复。

当前仅启用 HTTP 80；HTTPS 8443 未纳入规则。Tailscale 隧道本身提供链路加密，但该 HTTP 服务仍不应暴露到公网 WAN。

## IPv4 FORWARD 放行

华硕固件当前 FORWARD 链末尾有：

~~~sh
-A FORWARD -i br0 -j ACCEPT
-A FORWARD -j DROP
~~~

仅有 br0 入站放行不能放行从 tailscale0 进入、经 br0 发往旁路由的 Exit Node 流量。项目脚本管理以下规则：

~~~sh
iptables -A FORWARD -i tailscale0 -o br0 -j ACCEPT
~~~

规则必须位于最终无条件 DROP 之前，并且应紧邻该 DROP，确保不会绕过固件中位于其前面的 VPN/过滤规则。脚本读取 `iptables -S FORWARD`，动态定位最终 DROP 并插入其前；若链中没有显式最终 DROP，则将规则放在链尾。watchdog 和 `nat-start` 会重新检查规则位置。

规则所有权标记保存在 `/tmp/ts-rules-owned/`。clean 只清理由 apply/adopt 记录的防火墙规则，不盲目删除其他组件创建的规则。

这条规则是手机 Exit Node 完全断网问题的实测修复：临时插入后手机立即恢复访问。该规则只放行 tailscale0 到 br0，不改变其他接口的转发策略。

## 自定义 SNAT

Tailscale preferences 当前确认 `NoSNAT=true`，即关闭 Tailscale 内置 subnet SNAT。自定义规则为：

~~~sh
iptables -t nat -A POSTROUTING -s 100.64.0.0/10 -o br0 -j SNAT --to-source 192.168.50.1
~~~

SNAT 目标是让旁路由看到源地址 `192.168.50.1`。实机 A/B 测试确认：关闭内置 SNAT 后，自定义 SNAT 计数器增长；旁路由观察到源地址 192.168.50.1；远端手机通过蜂窝网络访问 LAN 和互联网分流正常。

Tailscale 可能显示关闭内置 SNAT 的通用健康警告。不能仅凭该警告认定自定义 SNAT 失效，应结合 FORWARD、POSTROUTING 计数器和端到端测试判断。

## DNS 流量路径

Tailnet Global nameserver 配置为 `192.168.50.3`。为确保远端客户端在使用 Exit Node 时也采用该 DNS，后台必须开启：

- `Override DNS servers`
- 对应 nameserver 的 `Use with exit node`

远端 iPhone 同时开启 `Use Tailscale DNS`。DNS 请求经 Tailscale 隧道进入 AX82U，匹配 5105 规则和 IPv4 table 1000，再由 `br0` 发往 `192.168.50.3:53`。自定义 SNAT 将来源转换为 `192.168.50.1`。

旁路由必须监听并允许来自 `192.168.50.1` 的 UDP/TCP 53 请求。若关闭 Override，客户端可能继续采用当前接入网络的本地 DNS，导致 DNS 查询绕过旁路由的解析/分流策略。该行为已通过 iPhone YouTube 访问测试验证。

`--accept-dns=false` 仅控制 AX82U 自身是否接受 Tailnet DNS，不会关闭远端 iPhone 的 Tailscale DNS。

## IPv6 阻断边界

IPv6 主路由表仍可能有 PPPoE WAN 默认路由。关键是 tailscale0 入站流量先命中优先级 5105，再进入 table 1000 的 unreachable 默认路由。IPv6 FORWARD 链默认策略也是 DROP。必须从远端客户端实际测试 IPv6；不能只看路由表就宣称端到端防泄漏完成。

## Tailscale 自动规则重复项观察

实机观察：IPv4 的 5210、5230、5250、5270 各一条；IPv6 对应四个优先级各两条相同规则。tailscaled 只有一个进程，`/jffs/scripts` 中未搜索到直接添加这些规则的命令。版本为 1.106.4，NetfilterMode=2（on）。

重复项来源尚未查明。相同规则重复通常不改变匹配结果，但不应盲目删除 Tailscale 管理的规则。维护窗口中可记录 tailscaled 停止前、停止后、重新启动后的 `ip -6 rule show`，定位生成时机。

## 状态检查命令

~~~sh
ip rule show
ip -6 rule show
ip route show table 1000
ip -6 route show table 1000
iptables -S FORWARD
iptables -t nat -nvL POSTROUTING
iptables-save -c -t nat
/jffs/scripts/ts-rules.sh show
/jffs/scripts/ts debug prefs
~~~

分享输出前检查并脱敏网络标识和设备地址。
