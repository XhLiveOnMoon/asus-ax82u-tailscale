# 故障排查与验证

## Exit Node IPv4 完全不通

依次检查：

1. 远端客户端是否选择了该 Exit Node。
2. 管理后台是否批准 Exit Node 和子网路由。
3. `ip rule show` 中是否存在优先级 5105 的 `tailscale0` 规则。
4. `ip route show table 1000` 是否有 `default via 192.168.50.3 dev br0`。
5. `iptables -S FORWARD` 中是否有 `-i tailscale0 -o br0 -j ACCEPT)，且位于最终无条件 DROP 之前。
6. `iptables -t nat -nvL POSTROUTING` 中自定义 SNAT 计数器是否增长。
7. 旁路由是否允许来自 `192.168.50.1` 的转发流量。

本设备曾出现手机能直连 ping 通 AX82U、但选择 Exit Node 后完全断网。原因是 FORWARD 链没有 tailscale0 到 br0 的放行规则；临时插入后立即恢复。当前脚本已将该规则纳入幂等恢复。

## DNS 正常但 YouTube 等服务无法访问

先确认 DNS 路径，不要立即修改路由或防火墙：

1. Tailnet Global nameservers 是否为 `192.168.50.3`。
2. 是否开启 `Override DNS servers`。
3. 该 nameserver 的 `Use with exit node` 是否开启。
4. iPhone 的 `Use Tailscale DNS` 是否开启。
5. 旁路由是否监听 UDP/TCP 53，并允许来自 `192.168.50.1` 的查询。
6. 检查旁路由 DNS 查询日志，确认 iPhone 的域名查询确实到达旁路由，并查看解析结果。

实机现象：Global nameserver 已设置为 192.168.50.3，iPhone 也开启了 Tailscale DNS，但后台关闭 Override 时 YouTube 无法正常访问；开启 Override 后恢复。原因是客户端采用 Tailnet DNS 与强制覆盖本地 DNS 是两个不同层次：未启用 Override 时，客户端可能继续使用当前网络的本地 DNS，绕过旁路由的 DNS 分流。

注意 `Override DNS servers` 是 Tailnet 级设置，会影响其他启用 Tailscale DNS 的设备。

## WAN 重连后策略规则缺失

WAN 网线插拔/PPPoE 恢复时，固件可能重建 NAT 或路由相关状态。本设备曾观察到 IPv4 5105 规则短暂缺失，而 daemon、tailscale0 和 table 1000 仍存在。

手动运行：

~~~sh
/jffs/scripts/ts-rules.sh check
~~~

能够恢复 IPv4 5105。随后进行 WAN 拔插测试，等待 watchdog 自动检查后，IPv4/IPv6 5105 规则和 table 1000 均保持正常。当前恢复机制包括：

- `nat-start`：厂商 NAT hook 后执行规则检查。
- watchdog：每分钟检查 daemon/socket 和自定义规则。
- `ts-rules.sh check`：幂等恢复缺失或位置不正确的规则。

检查：

~~~sh
ip rule show
ip -6 rule show
ip route show table 1000
/jffs/scripts/ts-rules.sh show
cru l | grep ts_watch
~~~

如果规则仍缺失，先保留现场输出，不要直接 flush 全部规则或盲目添加重复规则。

## Go heap arena 分配失败

症状：

~~~text
fatal error: out of memory allocating heap arena map
~~~

本设备曾因 `vm.overcommit_memory=2` 触发该问题。当前启动脚本在启动 tailscaled 前设置为 0。

~~~sh
cat /proc/sys/vm/overcommit_memory
~~~

## TUN 设备不存在

~~~sh
grep '^tun ' /proc/modules
ls -l /dev/net/tun
~~~

当前固件记录的模块路径为 `/lib/modules/4.1.52/kernel/drivers/net/tun.ko`。模块路径与内核版本绑定，升级固件后必须重新确认。

## tailscaled 未启动或 socket 异常

~~~sh
/jffs/scripts/ts-daemon.sh status
ps | grep '[t]ailscaled'
ls -l /var/run/tailscale/tailscaled.sock /tmp/tailscaled.sock
/jffs/scripts/ts-daemon.sh log
~~~

核对 state 文件是否存在、权限是否正确、启动脚本是否执行。PID 文件只用于定位进程；脚本还会核对 `/proc/PID/cmdline` 中的 tailscaled 和 state 路径，避免误杀 PID 复用后的其他进程。

## IPv6 Exit Node 阻断验证

从远端客户端选择 Exit Node 后测试 IPv6 公网访问。预期 IPv6 不应经该 Exit Node 出口访问公网。同时检查：

~~~sh
ip -6 rule show
ip -6 route show table 1000
ip6tables -nvL FORWARD
~~~

预期 5105 入接口规则存在，table 1000 默认路由为 unreachable。主表有 WAN IPv6 默认路由不等于 Tailscale 入站流量会走 WAN。

## 重复 IPv6 policy rules

观察记录：IPv6 的 5210、5230、5250、5270 各重复两次；IPv4 各一条；只有一个 tailscaled 进程；自定义脚本中未搜索到这些规则的添加命令。当前不盲目删除，不改变 Tailscale 自动规则。维护窗口中可分别记录守护进程停止前、停止后和重新启动后的规则列表。

## 完整重启后的检查清单

~~~sh
cat /proc/sys/vm/overcommit_memory
grep '^tun ' /proc/modules
ls -l /dev/net/tun
/jffs/scripts/ts-daemon.sh status
ps | grep '[t]ailscaled'
/jffs/scripts/ts status
/jffs/scripts/ts-rules.sh show
ip rule show
ip -6 rule show
iptables -S FORWARD
iptables -t nat -nvL POSTROUTING
cru l | grep ts_watch
~~~

最终以远端手机蜂窝网络实测家庭 LAN、IPv4 Exit Node 分流、DNS 解析和 IPv6 阻断。路由器本机输出不能替代端到端测试。
