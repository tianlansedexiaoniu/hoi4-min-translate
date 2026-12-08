#!/system/bin/sh
# ============================================================================
# Android 侧准备脚本（在 Android ROOT shell 里执行，不依赖 telnet）
#
# 用法（在 KernelSU / adb root / 任意 Android root shell）：
#   sh /sdcard/<部署文件夹>/scripts/android_side.sh
#
# 做三件事：
#   1) 启动 display_daemon（KernelSU 模块提供）
#   2) 把 daemon 的 socket bind mount 进 Kali chroot
#   3) 唤醒 Anland app（防冻结）+ 加白名单
#
# 说明：本脚本自身不引用 sdcard 路径，从任意位置运行均可；
#       仅下方 CHROOT 变量需按你的实际 chroot 路径确认。
# ============================================================================
CHROOT=/data/local/nhsystem/kali-arm64
DAEMON=/data/adb/modules/anland-daemon/display_daemon
HOSTSOCK=/data/local/tmp/display_daemon.sock
APP=com.anland.consumer

echo "=== [1/3] display daemon ==="
if ! ps -A | grep -q display_daemon; then
  [ -x "$DAEMON" ] || { echo "缺少 $DAEMON，请先安装 KernelSU 模块 anland-daemon"; exit 1; }
  setsid "$DAEMON" "$HOSTSOCK" </dev/null >/dev/null 2>&1 &
  sleep 2
fi
ps -A | grep display_daemon | grep -v grep || { echo "daemon 启动失败"; exit 1; }
echo "daemon OK"

echo "=== [2/3] bind mount socket 进 chroot ==="
mkdir -p "$CHROOT/run"
busybox umount "$CHROOT/run/display.sock" 2>/dev/null
busybox mount --bind "$HOSTSOCK" "$CHROOT/run/display.sock" 2>&1 || {
  echo "mount 失败，检查 $HOSTSOCK 是否存在"; exit 1;
}
ls -l "$CHROOT/run/display.sock"
echo "socket OK"

echo "=== [3/3] 唤醒 Anland app ==="
dumpsys deviceidle whitelist +$APP >/dev/null 2>&1
if ps -A | grep "$APP" | grep -q freezer; then
  am force-stop $APP
  sleep 1
  monkey -p $APP -c android.intent.category.LAUNCHER 1 >/dev/null 2>&1
  sleep 2
fi
ps -A | grep "$APP" | grep -v grep
echo "app OK"

echo "=== 完成。现在回到 chroot 运行 /restart_anland5.sh ==="
