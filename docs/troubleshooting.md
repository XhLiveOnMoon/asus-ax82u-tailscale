# 故障排查与验证

## Go heap arena 分配失败
症状：
```text
fatal error: out of memory allocating heap arena map
```
本设备曾因 vm.overcommit_memory=2 触发该问题。当前启动脚本在启动 tailscaled 前设置为 0。先检查该值和启动顺序，不要先更换二进制。
```sh
cat /proc/sys/vm/overcommit_memory
```

## TUN 设备不存在
```sh
grep '^tun ' /proc/modules
ls -l /dev/net/tun
```
当前固件记录的模块路径为 /lib/modules/4.1.52/kernel/drivers/net/tun.ko。模块路径与内核版本绑定，升级固件后必须重新确认。

## tailscaled 未启动
```sh
ps | grep '[t]ailscaled'
ls -l /var/run/tailscale/tailscaled.sock
/jffs/tailscale/tailscale --socket=/var/run/tailscale/tailscaled.sock status
```
核对 state 文件是否存在、权限是否正确、启动脚本是否执行。不要上传 state 文件。

## Exit Node IPv4 不通
依次检查远端客户端是否选择 Exit Node、后台是否批准路由、5105 入接口规则、IPv4 table 1000 下一跳、自定义 SNAT 规则计数器，以及旁路由是否允许来自 192.168.50.1 的转发流量。

## IPv6 Exit Node 阻断验证
从远端客户端选择 Exit Node 后测试 IPv6 公网访问。预期 IPv6 不应经该 Exit Node 出口访问公网。同时检查：
```sh
ip -6 rule show
ip -6 route show table 1000
```
预期 5105 入接口规则存在，table 1000 默认路由为 unreachable。主表有 WAN IPv6 默认路由不等于 Tailscale 入站流量会走 WAN。

## nat-start 未在重启时触发
本设备某次重启后未观察到 nat-start 测试日志新增，但插拔 WAN 触发 NAT 重建时确认钩子执行。开机恢复由 services-start 承担，nat-start 作为 NAT 重建后的补充。

## 重复 IPv6 policy rules
观察记录：IPv6 的 5210、5230、5250、5270 各重复两次；IPv4 各一条；只有一个 tailscaled 进程；自定义脚本中未搜索到这些规则的添加命令。当前不盲目删除，不改变 Tailscale 自动规则。维护窗口中可分别记录守护进程停止前、停止后和重新启动后的规则列表。

## 重启后检查清单
```sh
cat /proc/sys/vm/overcommit_memory
grep '^tun ' /proc/modules
ls -l /dev/net/tun
ps | grep '[t]ailscaled'
/jffs/scripts/ts status
/jffs/scripts/ts-rules.sh show
ip rule show
ip -6 rule show
iptables -t nat -nvL POSTROUTING
```
最后从远端手机蜂窝网络测试家庭 LAN、IPv4 Exit Node 分流和 IPv6 阻断。路由器本机输出不能替代端到端测试。