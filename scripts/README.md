# 路由器脚本

本目录保存从 RT-AX82U 实机同步并经审查整理的脚本。Tailscale 二进制、state、密钥和运行日志不纳入仓库。

| 文件 | 职责 |
|---|---|
| \`ts\` | CLI wrapper；\`up\` 成功后恢复路由器固定参数 |
| \`ts-daemon.sh\` | tailscaled 启停、PID/socket 健康检查及异常恢复 |
| \`ts-rules.sh\` | 策略路由、IPv6 unreachable、INPUT/FORWARD 和自定义 SNAT |
| \`services-start\` | overcommit、TUN、开机启动、规则恢复和 watchdog |
| \`services-stop\` | 撤销 watchdog、停止 daemon、清理自定义规则 |
| \`nat-start\` | 厂商 NAT hook 完成后恢复自定义规则 |

设备参数：RT-AX82U V1 / GNUton Merlin 3004.388.11_1-gnuton1；LAN br0 / 192.168.50.0/24；路由器 192.168.50.1；旁路由 192.168.50.3；Tailscale tailscale0 / UDP 41641；路由表 1000 / 优先级 5105。

## 恢复行为

- \`ts-rules.sh check\` 幂等恢复路由表、策略规则、INPUT、FORWARD 和 SNAT。
- FORWARD 放行规则动态插入最终无条件 DROP 之前，不依赖固定行号。
- \`services-start\` 负责开机初始化；不能依赖 \`nat-start\` 在每次启动时执行。
- \`nat-start\` 在 WAN/NAT 重建后补规则。
- 每分钟 watchdog 检查 daemon/socket，并重新检查自定义网络规则。
- \`services-stop\` 先停 daemon，再清理脚本管理的规则。

## 部署注意

先备份设备现有脚本；上传后执行 shell 语法检查并确认六个文件为 755。先执行 \`ts-rules.sh check\`，核对规则位置和计数器。远程唯一管理通道下不要直接执行 \`clean\` 或重启。通过真实重启、WAN 重拨和远端手机测试后，才将该版本视为设备上已验证部署。

更换固件、内核、接口名称或旁路由地址前必须复核参数。
