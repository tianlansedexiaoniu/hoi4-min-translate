#!/bin/bash
# ============================================================================
# Anland 5 launcher (Kali chroot / KSU device) — XFCE desktop on KWin backend.
# KWin renders the desktop into Anland shared buffers -> Android window.
# XFCE runs as X11 apps on KWin's Xwayland, with window decorations + 2x scale.
# Android side: Anland app screen_orientation=landscape (set in app Settings).
# Run as root in chroot. Re-run after each Android reboot.
# ============================================================================
SOCK=/run/display.sock

log(){ echo -e "\033[1;34m==> $*\033[0m"; }

# 1. ensure daemon socket mapped into chroot.
# The KernelSU module anland-daemon auto-starts display_daemon on boot, and the
# Anland app connects to it. Just open the Anland app on Android and keep it in
# the foreground — the socket will appear here. No telnet / no extra Android
# commands needed. If it stays missing, confirm the module is installed and the
# app is running (see docs).
if ! test -S "$SOCK"; then
  log "等待 Anland daemon socket ($SOCK)..."
  log "请在 Android 上打开 Anland app 并保持前台；KernelSU 模块会自动启动 daemon。"
  for i in $(seq 1 20); do
    test -S "$SOCK" && break
    sleep 1
  done
  if ! test -S "$SOCK"; then
    log "错误: 仍无 socket。确认 KernelSU 模块 anland-daemon 已安装、Anland app 已打开。"
    exit 1
  fi
  log "socket 已就绪"
fi

# 2. clean stale processes/sockets
for p in $(pgrep -f "kwin_wayland|xfdesktop|xfce4-panel|Xwayland" 2>/dev/null); do kill -9 "$p" 2>/dev/null; done
sleep 1
rm -f /tmp/.X11-unix/X* /tmp/.X*-lock /run/user/100000/wayland-* 2>/dev/null
mkdir -p /tmp/.X11-unix && chmod 1777 /tmp/.X11-unix

# 3. system + session dbus (system bus REQUIRED for xfdesktop icons/GVFS)
RDIR=/run/user/100000
mkdir -p /run/dbus "$RDIR"; chown kali:kali "$RDIR"; chmod 0700 "$RDIR"
# System bus must be LIVE (a stale socket file is not enough).
if ! dbus-send --system --dest=org.freedesktop.DBus --type=method_call /org/freedesktop/DBus org.freedesktop.DBus.ListNames >/dev/null 2>&1; then
    pkill -f "dbus-daemon --system" 2>/dev/null
    rm -f /run/dbus/system_bus_socket
    dbus-daemon --system --fork
    sleep 1
fi

# Session bus must be LIVE, not just a stale socket file. Test with dbus-send;
# if dead, kill stale daemon, remove socket, restart as kali user.
if ! su - kali -c "XDG_RUNTIME_DIR=$RDIR DBUS_SESSION_BUS_ADDRESS=unix:path=$RDIR/bus dbus-send --session --dest=org.freedesktop.DBus --type=method_call /org/freedesktop/DBus org.freedesktop.DBus.ListNames" >/dev/null 2>&1; then
    pkill -f "dbus-daemon --session --address=unix:path=$RDIR/bus" 2>/dev/null
    rm -f "$RDIR/bus"
    su - kali -c "dbus-daemon --session --address=unix:path=$RDIR/bus --fork" >/dev/null 2>&1
    sleep 1
fi
log "session dbus: $(su - kali -c "XDG_RUNTIME_DIR=$RDIR DBUS_SESSION_BUS_ADDRESS=unix:path=$RDIR/bus dbus-send --session --dest=org.freedesktop.DBus --type=method_call --print-reply /org/freedesktop/DBus org.freedesktop.DBus.ListNames 2>&1" | head -1)"

# 3b. Audio stack (PipeWire). AnlandBackend's audio engine connects to the default
# PipeWire socket via pw_context_connect(NULL), so pipewire must be running for
# Anland to capture desktop audio -> Android speaker. wireplumber creates the virtual
# anland-speaker/anland-mic nodes and sets them default; pipewire-pulse provides the
# PulseAudio API for ordinary apps (browser/game). All run as kali in the user session.
PWENV="XDG_RUNTIME_DIR=$RDIR DBUS_SESSION_BUS_ADDRESS=unix:path=$RDIR/bus"
for p in $(ps -eo pid,comm | awk '$2=="pipewire"||$2=="wireplumber"||$2=="pipewire-pulse"{print $1}'); do kill -9 $p 2>/dev/null; done
sleep 1
setsid su - kali -c "$PWENV pipewire" >/tmp/pipewire.log 2>&1 < /dev/null &
setsid su - kali -c "$PWENV wireplumber" >/tmp/wireplumber.log 2>&1 < /dev/null &
setsid su - kali -c "$PWENV pipewire-pulse" >/tmp/pipewire-pulse.log 2>&1 < /dev/null &
sleep 3
if [ -S "$RDIR/pipewire-0" ]; then log "pipewire socket OK"; else log "警告: pipewire 未就绪"; fi

# 4. KWin decoration (breeze) + 2x XFCE scaling
cat > /home/kali/.config/kwinrc <<'EOF'
[org.kde.kdecoration2]
Library=org.kde.breeze
Theme=Breeze

[Windows]
BorderSize=Normal
EOF
chown kali:kali /home/kali/.config/kwinrc

# 4b. Disable KDE screen locking permanently.
# In this chroot there is no ConsoleKit/LoginD session, so kscreenlocker_greet
# crashes (missing QML module org.kde.plasma.private.sessions). After 4 crashes
# KWin shows "The screen locker is broken and unlocking is not possible anymore"
# and the screen is stuck forever. Prevent it from ever triggering:
#   (a) disable the screensaver/lock in kscreensaverrc
#   (b) clear the Lock Session shortcut (Meta+L) in kglobalshortcutsrc
#   (c) neutralize the greeter binary as a last resort
cat > /home/kali/.config/kscreensaverrc <<'EOF'
[ScreenSaver]
Enabled=false
Lock=false
Timeout=0
EOF
if [ -f /home/kali/.config/kglobalshortcutsrc ]; then
  sed -i 's/^Lock Session=.*/Lock Session=none,none,Lock Session/' /home/kali/.config/kglobalshortcutsrc
fi
GREET=/usr/lib/aarch64-linux-gnu/libexec/kscreenlocker_greet
if [ -x "$GREET" ]; then chmod -x "$GREET" 2>/dev/null; fi
chown kali:kali /home/kali/.config/kscreensaverrc

# 5. launch KWin (Anland backend) with clean env
log "starting KWin (Anland backend) + Xwayland"
env -i HOME=/home/kali USER=kali SHELL=/bin/bash \
    PATH=/usr/local/bin:/usr/bin:/bin \
    XDG_RUNTIME_DIR="$RDIR" DBUS_SESSION_BUS_ADDRESS="unix:path=$RDIR/bus" \
    XDG_CURRENT_DESKTOP=XFCE XDG_SESSION_DESKTOP=XFCE XDG_SESSION_TYPE=wayland \
    LANG=C.UTF-8 LC_ALL=C.UTF-8 QT_QPA_PLATFORM=wayland \
    XCURSOR_THEME=Adwaita XCURSOR_SIZE=24 \
    ANLAND=1 ANLAND_SOCKET="$SOCK" ANLAND_DRM_DEVICE=/dev/dri/renderD128 \
    ANLAND_SKIP_IMPLICIT_SYNC_WAIT=1 \
    MESA_LOADER_DRIVER_OVERRIDE=kgsl GALLIUM_DRIVER=kgsl FD_FORCE_KGSL=1 \
    VK_ICD_FILENAMES=/usr/share/vulkan/icd.d/freedreno_icd.aarch64.json \
    kwin_wayland --xwayland &
KWIN_PID=$!

# 6. wait for Xwayland socket
XNUM=""
for i in $(seq 1 30); do
    XNUM=$(ls /tmp/.X11-unix/ 2>/dev/null | grep '^X' | head -1 | sed 's/X//')
    [ -n "$XNUM" ] && break
    sleep 1
done
[ -n "$XNUM" ] || XNUM=0
log "Xwayland on :$XNUM — starting XFCE (2x scale)"
# Xwayland runs as root here; allow local users to connect
DISPLAY=":$XNUM" xhost +local: >/dev/null 2>&1
# HOI4 can override the default X cursor; set an explicit visible pointer on root
su - kali -c "env -u WAYLAND_DISPLAY DISPLAY=:$XNUM xsetroot -cursor_name left_ptr" >/dev/null 2>&1

# 7. XFCE components with 2x scaling + xsettings
su - kali -c "XDG_RUNTIME_DIR=$RDIR DBUS_SESSION_BUS_ADDRESS=unix:path=$RDIR/bus xfconf-query -c xsettings -p /GDK/WindowScalingFactor -t int -s 2 --create" >/dev/null 2>&1
su - kali -c "XDG_RUNTIME_DIR=$RDIR DBUS_SESSION_BUS_ADDRESS=unix:path=$RDIR/bus xfconf-query -c xsettings -p /Xft/DPI -t int -s 192 --create" >/dev/null 2>&1
export DISPLAY=":$XNUM"
su - kali -c "env -u WAYLAND_DISPLAY DISPLAY=:$XNUM XDG_RUNTIME_DIR=$RDIR DBUS_SESSION_BUS_ADDRESS=unix:path=$RDIR/bus GDK_SCALE=2 xrdb -merge < <(echo 'Xft.dpi: 192')" >/dev/null 2>&1
su - kali -c "env -u WAYLAND_DISPLAY DISPLAY=:$XNUM XDG_RUNTIME_DIR=$RDIR DBUS_SESSION_BUS_ADDRESS=unix:path=$RDIR/bus GDK_SCALE=2 xfdesktop --disable-wm-check" >/tmp/xfd_anland5.log 2>&1 &
su - kali -c "env -u WAYLAND_DISPLAY DISPLAY=:$XNUM XDG_RUNTIME_DIR=$RDIR DBUS_SESSION_BUS_ADDRESS=unix:path=$RDIR/bus GDK_SCALE=2 xfce4-panel" >/tmp/panel_anland5.log 2>&1 &

# 7b. Verify both components came up; retry once if missing
sleep 3
if ! pgrep -x xfce4-panel >/dev/null 2>&1; then
    log "panel missing, retrying..."
    su - kali -c "env -u WAYLAND_DISPLAY DISPLAY=:$XNUM XDG_RUNTIME_DIR=$RDIR DBUS_SESSION_BUS_ADDRESS=unix:path=$RDIR/bus GDK_SCALE=2 xfce4-panel" >/tmp/panel_anland5.log 2>&1 &
fi
if ! pgrep -x xfdesktop >/dev/null 2>&1; then
    log "xfdesktop missing, retrying..."
    su - kali -c "env -u WAYLAND_DISPLAY DISPLAY=:$XNUM XDG_RUNTIME_DIR=$RDIR DBUS_SESSION_BUS_ADDRESS=unix:path=$RDIR/bus GDK_SCALE=2 xfdesktop --disable-wm-check" >/tmp/xfd_anland5.log 2>&1 &
fi
# HOI4 桌面图标服务：提供 FileManager1，让 xfdesktop 能执行 .desktop 图标
su - kali -c "DISPLAY=:$XNUM XDG_RUNTIME_DIR=$RDIR DBUS_SESSION_BUS_ADDRESS=unix:path=$RDIR/bus /home/kali/start_hoi4_icon_service.sh start" >/dev/null 2>&1

log "desktop: kwin=$KWIN_PID panel=$(pgrep -x xfce4-panel | tr '\n' ' ') xfdesktop=$(pgrep -x xfdesktop | tr '\n' ' ')"

log "Anland 5 desktop running (kwin pid $KWIN_PID)"
wait $KWIN_PID
