# 安装与启动

本文记录 RT-AX82U V1 上的运行前提、启动机制和已验证流程。不包含 Tailscale 二进制构建、下载或分发；二进制由维护者自行准备。

## 已验证环境

- ASUS RT-AX82U V1，ARMv7
- GNUton G Merlin 3004.388.11_1-gnuton1
- 内核 4.1.52
- Tailscale 1.106.4
- 不依赖 USB 或 Entware

本方案没有验证 RT-AX82U V2。不要把 V1 的内核模块路径、启动脚本或二进制直接用于 V2。

## 目录约定

~~~text
/jffs/tailscale/tailscaled
/jffs/tailscale/tailscale
/jffs/.tailscale/tailscaled.state
/var/run/tailscale/tailscaled.sock
/tmp/tailscaled.sock                 # socket 目录不可用时回退
/jffs/scripts/ts
/jffs/scripts/ts-daemon.sh
/jffs/scripts/ts-rules.sh
/jffs/scripts/services-start
/jffs/scripts/services-stop
/jffs/scripts/nat-start
~~~

state 文件保存在 JFFS，socket 和运行日志放在 tmpfs。state 文件应限制访问权限，不得复制到 Git 仓库。

## 运行前提

### TUN 初始化

实机内核配置中 CONFIG_TUN=m，模块路径记录为：

~~~text
/lib/modules/4.1.52/kernel/drivers/net/tun.ko
~~~

启动逻辑检查 tun 是否已加载，必要时 insmod；检查 `/dev/net/tun`，不存在时创建字符设备节点 c 10 200，并设置权限。固件升级后必须重新核实模块路径与内核匹配。

### Go runtime overcommit

本设备曾在 `/proc/sys/vm/overcommit_memory=2` 时出现：

~~~text
fatal error: out of memory allocating heap arena map
~~~

设置为 0 后 tailscaled 正常启动。因此当前 `services-start` 在启动守护进程前设置为 0。这是本设备实测 workaround，会改变系统内存 overcommit 策略，移植前应评估。

## 六份脚本的职责

| 文件 | 职责 |
|---|---|
| `ts` | CLI wrapper；`up` 成功后应用路由器固定参数 |
| `ts-daemon.sh` | tailscaled 启停、PID/socket 身份与健康检查、异常恢复 |
| `ts-rules.sh` | IPv4/IPv6 策略路由、INPUT（Tailscale SSH 22 / Web HTTP 80 / UDP 41641）、FORWARD 和自定义 SNAT |
| `services-start` | overcommit、TUN、开机启动、规则恢复和 watchdog |
| `services-stop` | 撤销 watchdog、停止 daemon、清理自定义规则 |
| `nat-start` | 厂商 NAT hook 完成后再次检查并恢复自定义规则 |

开机恢复由 `services-start` 承担；不能假定 `nat-start` 在每次启动时执行。WAN/NAT 重建时，`nat-start` 提供额外恢复入口；每分钟 watchdog 也会检查 daemon/socket 和自定义网络规则。

## 部署与验证

部署前备份设备现行脚本和规则。替换六份脚本后：

1. 确保六个脚本均为可执行权限（755）。
2. 对每个脚本执行 `/bin/sh -n 文件路径`。
3. 确认二进制、state 和 socket 路径与设备一致。
4. 执行 `/jffs/scripts/ts-rules.sh check`，核对 FORWARD 放行规则位于最终 DROP 之前。
5. 确认有本地/LAN 恢复通道后，再进行重启验证。

基础检查：

~~~sh
cat /proc/sys/vm/overcommit_memory
grep '^tun ' /proc/modules
ls -l /dev/net/tun
/jffs/scripts/ts-daemon.sh status
/jffs/scripts/ts status
/jffs/scripts/ts-rules.sh show
cru l | grep ts_watch
~~~

### 已完成的实机验证

- 六份脚本在路由器 BusyBox `/bin/sh` 下全部通过语法检查。
- 完整重启后，overcommit、TUN、daemon、socket、tailscale0、策略路由、FORWARD、SNAT 和 watchdog 均自动恢复。
- WAN 网线拔插、PPPoE 恢复后，watchdog 能自动恢复/维持 IPv4 5105 策略规则；IPv6 5105 和 table 1000 的 unreachable 路由正常。
- iPhone 使用蜂窝网络连接 Tailscale，家庭 LAN 访问、IPv4 Exit Node 经旁路由分流、IPv6 阻断均通过实测。
- Tailnet DNS 设置为旁路由 `192.168.50.3`，开启 `Override DNS servers`、nameserver 的 `Use with exit node`，iPhone 开启 `Use Tailscale DNS` 后，YouTube 访问恢复正常。

首次登录时按 `tailscale up` 输出的授权链接完成授权。不要把授权链接或 state 文件写入公开 issue、日志或仓库。
