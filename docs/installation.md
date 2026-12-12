# 安装与启动

本文记录已在 RT-AX82U V1 上验证的运行前提与启动机制。不包含 Tailscale 二进制构建、下载或分发；二进制由维护者自行准备。

## 环境
- 设备：ASUS RT-AX82U V1，ARMv7
- 固件：GNUton G Merlin 3004.388.11_1-gnuton1
- 内核记录：4.1.52
- 不依赖 USB 或 Entware

本方案没有验证 RT-AX82U V2。不要把 V1 的内核模块路径、启动脚本或二进制直接用于 V2。

## 目录约定
```text
/jffs/tailscale/tailscaled
/jffs/tailscale/tailscale
/jffs/.tailscale/tailscaled.state
/var/run/tailscale/tailscaled.sock
/jffs/scripts/ts
/jffs/scripts/ts-daemon.sh
/jffs/scripts/ts-rules.sh
/jffs/scripts/services-start
/jffs/scripts/services-stop
/jffs/scripts/nat-start
```

状态文件应限制访问权限，不得复制到 Git 仓库。

## TUN 初始化
实机内核配置中 CONFIG_TUN=m，模块路径记录为：
```text
/lib/modules/4.1.52/kernel/drivers/net/tun.ko
```
启动逻辑会检查 tun 是否已加载，必要时 insmod；检查 /dev/net/tun，不存在时创建 /dev/net 并创建字符设备节点 c 10 200，再设置权限。固件升级后必须重新核实模块路径与内核匹配。

## Go runtime overcommit
本设备曾在 /proc/sys/vm/overcommit_memory=2 时出现 Go runtime 错误：
```text
fatal error: out of memory allocating heap arena map
```
设置为 0 后 tailscaled 正常启动。因此当前 services-start 在启动守护进程前设置：
```sh
echo 0 > /proc/sys/vm/overcommit_memory
```
这是本设备实测 workaround，会改变系统内存 overcommit 策略，移植前应评估。

## 启动职责
- services-start：准备 overcommit 与 TUN，启动 tailscaled，恢复自定义路由规则并安排 watchdog。
- ts-daemon.sh：守护进程启动、状态检查与恢复（以同步的实机脚本为准）。
- ts-rules.sh：应用/检查策略路由表、策略规则和自定义 SNAT。
- nat-start：固件重建 WAN/NAT 时补充检查并恢复规则。
- services-stop：停止时清理逻辑（以实机脚本为准）。

实机重启验证中，services-start 成功启动 tailscaled 并恢复规则；该次重启未观察到 nat-start 被调用。WAN 插拔触发 NAT 重建时确认 nat-start 会执行。因此不能依赖 nat-start 作为唯一开机初始化入口。

## 启动验证
```sh
cat /proc/sys/vm/overcommit_memory
grep '^tun ' /proc/modules
ls -l /dev/net/tun
ps | grep '[t]ailscaled'
/jffs/tailscale/tailscale --socket=/var/run/tailscale/tailscaled.sock status
```
确认 overcommit 为 0、TUN 模块已加载、设备节点存在、tailscaled 只有预期进程且节点已登录在线。

首次登录时按 tailscale up 输出的授权链接完成授权。不要把授权链接或 state 文件写入公开 issue、日志或仓库。

管理 wrapper 的设计是普通命令透传；执行 ts up 时，在基础 up 成功后重新应用固定参数，避免手动 up 覆盖关键设置。具体实现以待同步脚本为准。