#!/bin/bash
# ============================================================================
# Anland 5.x + XFCE 从零部署一键脚本（在 Kali chroot 内以 root 运行）
#
# 覆盖范围（对应《完整部署文档.md》）：
#   - 安装 chroot 侧依赖包
#   - 确认 GPU（Mesa kgsl/turnip + /dev/dri/renderD128）
#   - 安装打补丁的 KWin + Xwayland（预编译 .deb，或触发 build.sh 编译）
#   - 写 KWin 配置（装饰）/ 光标配置 / HOI4 图标服务
#   - 安装启动脚本 + 一键重启脚本
#   - Android 侧步骤会打印出来提示手动执行（模块/APK 无法在 chroot 内安装）
#
# 用法（在部署文件夹内任意位置运行均可）：
#   bash /sdcard/<部署文件夹>/scripts/deploy_all.sh
# ============================================================================
set -u
# 自动定位：D = 本脚本所在 scripts/ 的父目录（即部署文件夹根目录）
D="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
log(){ echo -e "\033[1;32m[deploy]\033[0m $*"; }
warn(){ echo -e "\033[1;33m[warn]\033[0m $*"; }

[ "$(id -u)" -eq 0 ] || { echo "请用 root 在 chroot 内运行"; exit 1; }

log "1/7 安装 chroot 依赖包"
DEBIAN_FRONTEND=noninteractive apt-get update -qq
DEBIAN_FRONTEND=noninteractive apt-get install -y -qq \
  dbus dbus-x11 x11-xserver-utils x11-utils xdotool xauth \
  xfce4 xfce4-panel thunar \
  python3-dbus gir1.2-glib-2.0 python3-gi \
  pipewire wireplumber pipewire-pulse pavucontrol \
  breeze-icon-theme 2>/dev/null || warn "部分包装失败（可忽略非关键项）"

log "2/7 检查 GPU 环境"
ls -l /dev/dri/renderD128 2>/dev/null || warn "/dev/dri/renderD128 不存在"
dpkg -l 2>/dev/null | grep -E "mesa-vulkan-drivers|libgl1-mesa-dri" | head -2

log "3/7 安装打补丁的 KWin + Xwayland"
if [ -d "$D/prebuilt_debs" ] && ls "$D/prebuilt_debs"/*.deb >/dev/null 2>&1; then
    log "使用预编译 .deb 安装"
    dpkg -i "$D"/prebuilt_debs/*.deb 2>/dev/null || warn "dpkg -i 有警告，检查上方输出"
else
    log "无预编译包，从源码编译（需要 kwin-overlay + patch + build.sh）"
    mkdir -p /tmp/anland-build
    cp -a "$D"/scripts/build.sh "$D"/scripts/kwin.patch "$D"/scripts/xwayland.patch /tmp/anland-build/
    mkdir -p /tmp/anland-build/kwin/src/backends
    cp -a "$D"/kwin-overlay/anland /tmp/anland-build/kwin/src/backends/
    ( cd /tmp/anland-build && ANLAND_INSTALL=1 bash build.sh ) || warn "编译失败，见文档第四节"
fi
ldconfig 2>/dev/null

log "4/7 写 KWin 装饰配置"
cat > /home/kali/.config/kwinrc <<'EOF'
[org.kde.kdecoration2]
Library=org.kde.breeze
Theme=Breeze

[Windows]
BorderSize=Normal
EOF
chown kali:kali /home/kali/.config/kwinrc

log "5/7 写光标配置（防 HOI4 改指针后无光标）"
cat > /home/kali/.config/kcminputrc <<'EOF'
[Mouse]
cursorTheme=Adwaita
cursorSize=24
EOF
chown kali:kali /home/kali/.config/kcminputrc

log "6/7 安装启动/重启/图标服务脚本"
install -m 755 "$D"/scripts/start_xfce_anland5.sh /home/kali/start_xfce_anland5.sh
install -m 755 "$D"/scripts/restart_anland5.sh    /home/kali/restart_anland5.sh
install -m 755 /home/kali/restart_anland5.sh      /restart_anland5.sh
install -m 644 /home/kali/restart_anland5.sh      /sdcard/restart_anland5.sh
install -m 755 "$D"/scripts/start_hoi4_icon_service.sh /home/kali/start_hoi4_icon_service.sh
install -m 755 "$D"/scripts/hoi4_icon_service.py       /home/kali/hoi4_icon_service.py
install -m 755 "$D"/scripts/hoi4.sh                    /home/kali/hoi4.sh
mkdir -p /home/kali/Desktop
install -m 644 "$D"/scripts/hoi4.desktop /home/kali/Desktop/hoi4.desktop

log "6.5/7 安装 box64 v0.4.5 (Dynarec)"
if [ -f "$D/prebuilt_box64/box64_v0.4.5_dynarec" ]; then
    cp -a /usr/bin/box64 /usr/bin/box64.orig 2>/dev/null || true
    install -m 755 "$D/prebuilt_box64/box64_v0.4.5_dynarec" /usr/bin/box64
    log "box64: $(/usr/bin/box64 -v 2>&1 | head -1)"
else
    warn "未找到预编译 box64，请手动安装 v0.4.5+Dynarec（见文档）"
fi

log "7/7 Android 侧手动步骤（chroot 内无法代劳，请按文档执行）"
cat <<EOF

  [Android 侧 - 用 adb shell 或 KernelSU 终端，无需 telnet]
  1) 确认 KernelSU 模块 anland-daemon 已安装：
       /data/adb/modules/anland-daemon/  (含 display_daemon / service.sh / sepolicy.rule)
  2) 安装 Anland 5.24 APK（/sdcard/Download/Anland-v5.24.apk）
     - 设置 Screen orientation = landscape
     - 关闭 Touchpad Mode
     - 打开 app 保持前台
  3) 在 Android root shell 里一键完成 daemon 启动 + socket 映射 + app 唤醒：
       sh "$D/scripts/android_side.sh"

  完成后在 chroot 运行： /restart_anland5.sh
  看到 "桌面已就绪" 即部署成功。
EOF
log "部署完成。详细步骤见 $D/docs/完整部署文档.md"
