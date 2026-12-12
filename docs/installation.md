# 安装与启动

本文记录 RT-AX82U V1 上的运行前提与启动机制。不包含 Tailscale 二进制构建、下载或分发；二进制由维护者自行准备。

## 环境

- ASUS RT-AX82U V1，ARMv7
- GNUton G Merlin 3004.388.11_1-gnuton1
- 内核记录：4.1.52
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

## TUN 初始化

实机内核配置中 CONFIG_TUN=m，模块路径记录为：

~~~text
/lib/modules/4.1.52/kernel/drivers/net/tun.ko
~~~

启动逻辑检查 tun 是否已加载，必要时 insmod；检查 /dev/net/tun，不存在时创建字符设备节点 c 10 200，并设置权限。固件升级后必须重新核实模块路径与内核匹配。

## Go runtime overcommit

本设备曾在 /proc/sys/vm/overcommit_memory=2 时出现：

~~~text
fatal error: out of memory allocating heap arena map
~~~

设置为 0 后 tailscaled 正常启动。因此当前 services-start 在启动守护进程前设置为 0。这是本设备实测 workaround，会改变系统内存 overcommit 策略，移植前应评估。

## 启动与恢复职责

- services-start：设置 overcommit、准备 TUN、等待系统时间、启动 tailscaled、恢复网络规则并安装 watchdog。
- ts-daemon.sh：核对 PID 对应进程命令行和 socket；异常时安全重启，不向无法确认身份的 PID 发送信号。
- ts-rules.sh：幂等恢复 IPv4/IPv6 策略路由、INPUT/FORWARD 规则和自定义 SNAT；用 /tmp 下的临时标记跟踪本次启动期间由脚本接管的防火墙规则。
- nat-start：厂商 NAT hook 完成后补充恢复自定义规则。
- services-stop：撤销 watchdog，停止 daemon，再清理自定义规则。

本设备实测某次重启未观察到 nat-start 执行；WAN 插拔触发 NAT 重建时确认 nat-start 会执行。因此开机恢复由 services-start 承担，nat-start 只是补充入口。

## 部署步骤

1. 备份当前设备脚本和规则。
2. 将 scripts/ 下文件复制到 /jffs/scripts/。
3. 执行 chmod 755，确保六个脚本均可执行。
4. 对每个文件执行 /bin/sh -n 文件路径。
5. 确认二进制、state 和 socket 路径与设备一致。
6. 执行 /jffs/scripts/ts-rules.sh check，检查 FORWARD 放行规则位于最终 DROP 之前。
7. 确认有本地/LAN 恢复通道后，再进行重启验证。

## 启动验证

~~~sh
cat /proc/sys/vm/overcommit_memory
grep '^tun ' /proc/modules
ls -l /dev/net/tun
ps | grep '[t]ailscaled'
/jffs/scripts/ts-daemon.sh status
/jffs/scripts/ts status
/jffs/scripts/ts-rules.sh show
cru l | grep ts_watch
~~~

首次登录时按 tailscale up 输出的授权链接完成授权。不要把授权链接或 state 文件写入公开 issue、日志或仓库。
