#!/bin/bash
# ============================================================================
# 一键重启 Anland 5 桌面（图标 + 菜单 + 触控）
# 用法：在 chroot root 下执行  /home/kali/restart_anland5.sh
#
# 说明：本脚本只做 chroot 内的事（清理 + 启动桌面）。
# Android 侧的 daemon 重启 / socket 映射 / app 唤醒请在 Android root shell
# 里执行 scripts/android_side.sh（不依赖 telnet）。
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
    log "错误: socket 不可用。请先在 Android root shell 里执行 android_side.sh："
    log "  sh <部署文件夹>/scripts/android_side.sh"
    exit 1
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
