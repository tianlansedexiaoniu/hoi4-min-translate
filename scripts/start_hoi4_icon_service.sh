#!/bin/bash
# HOI4 桌面图标自包含服务（不依赖 thunar）
# 作用：提供 org.freedesktop.FileManager1 D-Bus 接口 + 图标信任标记
# 用法：/home/kali/start_hoi4_icon_service.sh [start|stop|status]
RDIR=/run/user/100000
export DISPLAY=:0
export XDG_RUNTIME_DIR=$RDIR
export DBUS_SESSION_BUS_ADDRESS=unix:path=$RDIR/bus
SERVICE=/home/kali/hoi4_icon_service.py
ICON=/home/kali/Desktop/hoi4.desktop

case "${1:-start}" in
start)
  # 标记图标可信（XFCE 要求）
  gio set "$ICON" metadata::trusted true 2>/dev/null
  # 启动 D-Bus 服务（若未运行）
  if ! dbus-send --session --dest=org.freedesktop.DBus --type=method_call \
       --print-reply /org/freedesktop/DBus org.freedesktop.DBus.ListNames 2>/dev/null \
       | grep -q 'org.freedesktop.FileManager1'; then
    setsid python3 "$SERVICE" >/tmp/hoi4_icon_service.log 2>&1 < /dev/null &
  fi
  ;;
stop)
  pkill -f 'hoi4_icon_service.py' 2>/dev/null
  ;;
status)
  if dbus-send --session --dest=org.freedesktop.DBus --type=method_call \
       --print-reply /org/freedesktop/DBus org.freedesktop.DBus.ListNames 2>/dev/null \
       | grep -q 'org.freedesktop.FileManager1'; then
    echo "FileManager1: ON"
  else
    echo "FileManager1: OFF"
  fi
  ;;
esac
