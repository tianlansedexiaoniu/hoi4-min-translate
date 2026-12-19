#!/bin/bash
# ============================================================================
# 一键重启 Anland 5 桌面（图标 + 菜单 + 触控 + 音频）
# 用法：在 chroot root 下执行  /home/kali/restart_anland5.sh
#
# 说明：本脚本只做 chroot 内的事（清理 + 启动桌面 + 音频栈）。
# Android 侧：KernelSU 模块开机会自动起 daemon，只需在 Android 上打开 Anland
# app 并保持前台，socket 就会出现——无需 telnet、无需额外命令。
# 若 socket 始终不出现，可选用 scripts/android_side.sh 在 Android root shell 排障。
# ============================================================================
RDIR=/run/user/100000
SOCK=/run/display.sock
log(){ echo -e "\033[1;32m[restart]\033[0m $*"; }

log "停止旧图形进程..."
for p in $(pgrep -f "kwin_wayland|xfdesktop|xfce4-panel|Xwayland" 2>/dev/null); do kill -9 $p 2>/dev/null; done
sleep 1
rm -f /tmp/.X*-lock /tmp/.X11-unix/X* "$RDIR"/wayland-* 2>/dev/null
mkdir -p /tmp/.X11-unix; chmod 1777 /tmp/.X11-unix
log "旧进程已清理"

# 只检测 socket，不再通过 telnet 操作 Android 侧
log "检查 display daemon socket..."
if python3 -c "import socket;s=socket.socket(socket.AF_UNIX);s.connect('$SOCK')" 2>/dev/null; then
    log "daemon socket OK"
else
    log "等待 Anland app 连接（最多 20 秒）..."
    for i in $(seq 1 20); do
        python3 -c "import socket;s=socket.socket(socket.AF_UNIX);s.connect('$SOCK')" 2>/dev/null && break
        sleep 1
    done
    if python3 -c "import socket;s=socket.socket(socket.AF_UNIX);s.connect('$SOCK')" 2>/dev/null; then
        log "daemon socket OK（app 已连接）"
    else
        log "错误: 仍无 socket。请在 Android 上打开 Anland app 并保持前台；"
        log "  确认 KernelSU 模块 anland-daemon 已安装。排障可选 scripts/android_side.sh。"
        exit 1
    fi
fi

log "启动桌面（含图标+菜单）..."
# setsid + </dev/null detaches the desktop from this script's session so it
# survives when the script exits (plain '&' gets killed by SIGHUP).
setsid /home/kali/start_xfce_anland5.sh "$SOCK" >/tmp/anland5_oneclick.log 2>&1 < /dev/null &
sleep 14
if pgrep -x xfce4-panel >/dev/null 2>&1 && pgrep -x xfdesktop >/dev/null 2>&1; then
    log "桌面已就绪: panel=$(pgrep -x xfce4-panel | tr '\n' ' ') xfdesktop=$(pgrep -x xfdesktop | tr '\n' ' ')"
else
    log "警告: 组件未全部启动，查看 /tmp/anland5_oneclick.log"
fi
