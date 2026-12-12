# 路由器脚本

此目录用于保存从 RT-AX82U 实机同步的脚本原文，不存放 Tailscale 二进制或 state 文件。

计划纳入：
- ts：管理 wrapper，up 时固定应用项目参数。
- ts-daemon.sh：tailscaled 启动、状态检查和恢复。
- ts-rules.sh：IPv4/IPv6 策略路由与自定义 SNAT。
- services-start：开机初始化、守护进程启动和 watchdog。
- services-stop：服务停止处理。
- nat-start：WAN/NAT 重建后的规则恢复。

## 同步状态
当前会话上下文保存了脚本的功能、关键参数和部分片段，但没有全部脚本的完整最终正文。因此本目录暂不放置猜测重写的版本。需要从路由器读取实际文件并逐个提交，确保仓库与设备当前运行版本一致。

## 从路由器读取
```sh
for f in ts ts-daemon.sh ts-rules.sh services-start services-stop nat-start; do
    echo "===== /jffs/scripts/$f ====="
    if [ -f "/jffs/scripts/$f" ]; then
        ls -l "/jffs/scripts/$f"
        cat "/jffs/scripts/$f"
    else
        echo MISSING
    fi
done
```

提交前移除密码、token、授权链接、私钥、state 内容和敏感日志。不要因为文件名相同就覆盖已有文件；先比较差异。

路由器脚本通常应保持 755 权限。通过本地 Git 克隆/提交维护时，请确认可执行文件模式为 100755。