#!/bin/bash
# ============================================================================
# Anland 5.x + XFCE + HOI4 环境 一键配置工具（在 Kali chroot 内以 root 运行）
# ----------------------------------------------------------------------------
# 本工具完成【除安装 HOI4 游戏本体之外的全部配置】：
#   1. 安装 chroot 侧依赖包（含 PipeWire 音频栈）
#   2. 检查 GPU 环境（Mesa kgsl/turnip + /dev/dri/renderD128）
#   3. 安装打补丁的 KWin + Xwayland（预编译 .deb，缺则触发源码编译）
#   4. 写 KWin 装饰 / 光标 / box64 转译优化配置
#   5. 安装全部脚本（桌面 / 重启 / 图标服务 / HOI4 启动器 / 安装器）
#   6. 安装 box64 v0.4.5（Dynarec + 死锁修复，预编译免编译）
#   7. 打印 Android 侧步骤 + HOI4 游戏文件放置路径提示
#
# ★ 不安装 HOI4 游戏本体（11GB）。最后一步提示你把游戏文件放在哪，
#   然后运行 install_hoi4.sh 完成游戏安装与配置。
#
# 用法：bash /sdcard/<部署文件夹>/scripts/deploy_all.sh
# ============================================================================
set -u
D="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"   # 部署文件夹根目录
log(){ echo -e "\033[1;32m[deploy]\033[0m $*"; }
warn(){ echo -e "\033[1;33m[warn]\033[0m $*"; }

[ "$(id -u)" -eq 0 ] || { echo "请用 root 在 chroot 内运行"; exit 1; }

log "[1/7] 安装 chroot 依赖包（含音频栈）"
DEBIAN_FRONTEND=noninteractive apt-get update -qq
DEBIAN_FRONTEND=noninteractive apt-get install -y -qq \
  dbus dbus-x11 x11-xserver-utils x11-utils xdotool xauth \
  xfce4 xfce4-panel thunar \
  python3-dbus gir1.2-glib-2.0 python3-gi \
  pipewire wireplumber pipewire-pulse pavucontrol \
  breeze-icon-theme 2>/dev/null || warn "部分包装失败（可忽略非关键项）"

log "[2/7] 检查 GPU 环境"
ls -l /dev/dri/renderD128 2>/dev/null || warn "/dev/dri/renderD128 不存在，硬件加速可能不可用"
dpkg -l 2>/dev/null | grep -E "mesa-vulkan-drivers|libgl1-mesa-dri" | head -2 || warn "Mesa 驱动未确认"

log "[3/7] 安装打补丁的 KWin + Xwayland"
if [ -d "$D/prebuilt_debs" ] && ls "$D/prebuilt_debs"/*.deb >/dev/null 2>&1; then
    log "使用预编译 .deb 安装"
    dpkg -i "$D"/prebuilt_debs/*.deb 2>/dev/null || warn "dpkg -i 有警告，检查上方输出"
else
    log "无预编译包，尝试从源码编译"
    mkdir -p /tmp/anland-build
    cp -a "$D"/scripts/build.sh "$D"/scripts/kwin.patch "$D"/scripts/xwayland.patch /tmp/anland-build/ 2>/dev/null
    mkdir -p /tmp/anland-build/kwin/src/backends
    cp -a "$D"/kwin-overlay/anland /tmp/anland-build/kwin/src/backends/ 2>/dev/null
    ( cd /tmp/anland-build && ANLAND_INSTALL=1 bash build.sh ) || warn "编译失败，见文档第四节"
fi
ldconfig 2>/dev/null

log "[4/7] 写 KWin 装饰 / 光标 / box64 转译优化配置"
cat > /home/kali/.config/kwinrc <<'EOF'
[org.kde.kdecoration2]
Library=org.kde.breeze
Theme=Breeze

[Windows]
BorderSize=Normal
EOF
cat > /home/kali/.config/kcminputrc <<'EOF'
[Mouse]
cursorTheme=Adwaita
cursorSize=24
EOF
cat > /home/kali/.box64rc <<'EOF'
[hoi4]
# 策略/模拟类负载最优配置（box64 v0.4.5 ARM64）：HOI4 时间流速大幅提升
BOX64_DYNAREC_FORWARD=1024
EOF
chown kali:kali /home/kali/.config/kwinrc /home/kali/.config/kcminputrc /home/kali/.box64rc

log "[5/7] 安装全部脚本（桌面 / 重启 / 图标 / HOI4 启动器 / 安装器）"
install -m 755 "$D"/scripts/start_xfce_anland5.sh /home/kali/start_xfce_anland5.sh
install -m 755 "$D"/scripts/restart_anland5.sh    /home/kali/restart_anland5.sh
install -m 755 /home/kali/restart_anland5.sh      /restart_anland5.sh
install -m 644 /home/kali/restart_anland5.sh      /sdcard/restart_anland5.sh
install -m 755 "$D"/scripts/start_hoi4_icon_service.sh /home/kali/start_hoi4_icon_service.sh
install -m 755 "$D"/scripts/hoi4_icon_service.py       /home/kali/hoi4_icon_service.py
install -m 755 "$D"/scripts/hoi4.sh                    /home/kali/hoi4.sh
install -m 755 "$D"/scripts/install_hoi4.sh            /home/kali/install_hoi4.sh
mkdir -p /home/kali/Desktop
install -m 644 "$D"/scripts/hoi4.desktop /home/kali/Desktop/hoi4.desktop

log "[6/7] 安装 box64 v0.4.5（Dynarec + 死锁修复）"
if [ -f "$D/prebuilt_box64/box64_v0.4.5_dynarec" ]; then
    cp -a /usr/bin/box64 /usr/bin/box64.orig 2>/dev/null || true
    install -m 755 "$D/prebuilt_box64/box64_v0.4.5_dynarec" /usr/bin/box64
    log "box64: $(/usr/bin/box64 -v 2>&1 | head -1)"
else
    warn "未找到预编译 box64，请手动安装 v0.4.5+Dynarec（见文档或 scripts/build_box64.sh）"
fi

log "[7/7] Android 侧步骤 + HOI4 游戏文件放置提示"
cat <<EOF

  ── Android 侧（adb shell / KernelSU 终端，无需 telnet）──
  1) 确认 KernelSU 模块 anland-daemon 已安装：
       /data/adb/modules/anland-daemon/  (display_daemon / service.sh / sepolicy.rule)
     模块 zip 在本包： anland-daemon.zip
  2) 安装 Anland 5.24 APK（本包：Anland-v5.24.apk）
     - Screen orientation = landscape
     - 关闭 Touchpad Mode
     - 打开 app 保持前台
  3) Android root shell 一键启动 daemon + socket 映射 + app 唤醒：
       sh "$D/scripts/android_side.sh"

  ── HOI4 游戏本体（★ 本工具不自动安装 11GB 游戏）──
  把 HOI4 1.19.2 游戏目录放到：  /opt/hoi4
    即 /opt/hoi4/hoi4 可执行文件存在（42 DLC 完整）。
  若游戏源在别处，用环境变量指定后安装：
       SRC_GAME=/你的/游戏源路径 bash /home/kali/install_hoi4.sh install
  游戏配置（全屏 2670x1200 / 简体中文 / UI 1.3x）：
       bash /home/kali/install_hoi4.sh config

  ── 启动 ──
  Android 打开 Anland app 后，在 chroot 运行：  /restart_anland5.sh
  看到 "桌面已就绪" 即成功，再点面板 HOI4 图标或运行 /home/kali/hoi4.sh 开玩。
EOF
log "全部配置完成。详细文档：$D/docs/完整部署文档.md"
