#!/bin/bash
# ============================================================================
# HOI4 1.19.2 一键安装 + 配置脚本  (aarch64 / Kali chroot / box64)
# ----------------------------------------------------------------------------
# 运行环境：Android 15 内核 + Kali arm64 chroot + Anland5 桌面
# 游戏本体：x86-64 ELF，由 box64 Dynarec 转译执行（非原生）
# 用法（root 权限）：
#   bash /home/kali/install_hoi4.sh all        # 全流程（推荐）
#   bash /home/kali/install_hoi4.sh check      # 只体检，不改任何东西
#   bash /home/kali/install_hoi4.sh install    # 仅安装/恢复游戏本体
#   bash /home/kali/install_hoi4.sh config     # 仅写游戏配置（全屏/中文/UI）
#   bash /home/kali/install_hoi4.sh launcher   # 仅重建启动脚本+面板图标
#   bash /home/kali/install_hoi4.sh service    # 仅启动图标 D-Bus 服务
#   bash /home/kali/install_hoi4.sh start      # 启动游戏
#   bash /home/kali/install_hoi4.sh stop       # 停止游戏
#
# 安全约定：本脚本只操作游戏相关路径，绝不修改 zram / swappiness / sysctl / 内核参数。
# ============================================================================
set -u

# ---------- 路径常量（改这里即可适配环境）----------
# 游戏源：用环境变量 SRC_GAME 覆盖，或把游戏解压到下面的默认路径。
# 请指向你自己的游戏源（发布者机器上的备份路径不适用）。
SRC_GAME="${SRC_GAME:-/sdcard/hoi4-src/pkg/opt/hoi4}"   # 完整游戏源（含 42 DLC）
SRC_TAR="${SRC_TAR:-/sdcard/hoi4-src}"                  # jc141 原始解包目录（备用源）
GAME_DIR="/opt/hoi4"
GAME_BIN="$GAME_DIR/hoi4"
BOX64="/usr/bin/box64"                    # v0.4.5 + Dynarec（见 prebuilt_box64/）
USER_NAME="kali"
USER_HOME="/home/kali"
CONF_DIR="$USER_HOME/.local/share/Paradox Interactive/Hearts of Iron IV"
GSE_DIR="$USER_HOME/.local/share/GSE Saves/settings"
CACHE_DIR="$USER_HOME/.cache/box64"
LAUNCH_SH="$USER_HOME/hoi4.sh"
DESKTOP_ICON="$USER_HOME/Desktop/hoi4.desktop"
PANEL_DIR="$USER_HOME/.config/xfce4/panel/launcher-23"
PANEL_ICON="$PANEL_DIR/17964641002.desktop"
ICON_SVC="$USER_HOME/hoi4_icon_service.py"
ICON_SVC_SH="$USER_HOME/start_hoi4_icon_service.sh"
XFCONF_XML="$USER_HOME/.config/xfce4/xfconf/xfce-perchannel-xml/xfce4-panel.xml"
RDIR="/run/user/100000"

log(){ echo -e "\033[1;36m[HOI4]\033[0m $*"; }
warn(){ echo -e "\033[1;33m[WARN]\033[0m $*"; }
ok(){ echo -e "\033[1;32m[ OK ]\033[0m $*"; }

# ============================================================================
# 1. 安装/恢复游戏本体
# ============================================================================
do_install(){
  log "检查游戏本体..."
  if [ -x "$GAME_BIN" ] && [ -d "$GAME_DIR/dlc" ]; then
    ok "游戏已存在：$GAME_BIN ($(ls -d "$GAME_DIR"/dlc/*/ 2>/dev/null | wc -l) 个 DLC)"
    return 0
  fi
  if [ ! -d "$SRC_GAME" ]; then
    warn "源目录 $SRC_GAME 不存在，尝试从 deb 解包..."
    DEB_SRC="${SRC_DEB:-/sdcard/hoi4-src/hearts-of-iron-iv_1.19.2_amd64.deb}"
    if [ -f "$DEB_SRC" ]; then
      mkdir -p /sdcard/hoi4-src/pkg
      dpkg-deb -x "$DEB_SRC" /sdcard/hoi4-src/pkg
      SRC_GAME="/sdcard/hoi4-src/pkg/opt/hoi4"
    else
      warn "找不到任何游戏源，跳过安装。请把游戏放到 $SRC_GAME"
      return 1
    fi
  fi
  log "从 $SRC_GAME 恢复到 $GAME_DIR (约 11 GB)..."
  rm -rf "$GAME_DIR"
  cp -a "$SRC_GAME" "$GAME_DIR"
  chown -R "$USER_NAME:$USER_NAME" "$GAME_DIR" 2>/dev/null || true
  ok "游戏恢复完成：$([ -x "$GAME_BIN" ] && echo OK || echo 失败)，DLC $(ls -d "$GAME_DIR"/dlc/*/ 2>/dev/null | wc -l) 个"
}

# ============================================================================
# 2. 写游戏配置（全屏 + 中文 + UI 缩放）
# ============================================================================
do_config(){
  log "写入游戏配置..."
  mkdir -p "$CONF_DIR" "$GSE_DIR"
  # 全屏 / UI：用 python 精确改 settings.txt，保留其他字段
  python3 - "$CONF_DIR/settings.txt" <<'PY'
import sys, os
p=sys.argv[1]
if not os.path.exists(p):
    print("  settings.txt 不存在，跳过（首次启动游戏后会自动生成）")
    sys.exit(0)
s=open(p,encoding='utf-8',errors='surrogateescape').read()
def setval(key,val):
    global s
    import re
    s=re.sub(r'(\b'+re.escape(key)+r'=)[^\r\n]*', r'\g<1>'+val, s)
setval('size','{ x=2670 y=1200 }')
setval('min_gui','{ x=1280 y=720 }')
setval('gui_scale','1.600000')
setval('fullScreen','yes')
setval('borderless','yes')
setval('shadows','no')
setval('multi_sampling','0')
open(p,'w',encoding='utf-8',errors='surrogateescape').write(s)
print("  settings.txt: 全屏 2670x1200 / UI 1.3x / 关阴影")
PY
  # 中文语言：pdx_settings.txt
  cat > "$CONF_DIR/pdx_settings.txt" <<'EOF'
"System"={
	"language"={
		value="l_simp_chinese"
		version=0
	}
}
EOF
  # Goldberg 模拟器语言
  if [ -f "$GSE_DIR/configs.user.ini" ]; then
    sed -i 's/^language=.*/language=schinese/' "$GSE_DIR/configs.user.ini"
  fi
  chown -R "$USER_NAME:$USER_NAME" "$USER_HOME/.local/share" 2>/dev/null || true
  ok "配置完成（全屏 / 简体中文 / UI 1.3x）"
}

# ============================================================================
# 3. 启动脚本 + 面板图标
# ============================================================================
do_launcher(){
  log "创建启动脚本..."
  cat > "$LAUNCH_SH" <<EOF
#!/bin/bash
cd "$USER_HOME/hoi4run"
export DISPLAY=:0 XDG_RUNTIME_DIR=$RDIR
export XDG_DATA_HOME=$USER_HOME/.local/share XDG_CACHE_HOME=$USER_HOME/.cache
export BOX64_LD_LIBRARY_PATH=/usr/x86_64-linux-gnu/lib:$GAME_DIR
exec $BOX64 $GAME_BIN -dx11
EOF
  chmod +x "$LAUNCH_SH"
  # 桌面图标（最简格式）
  mkdir -p "$USER_HOME/Desktop"
  cat > "$DESKTOP_ICON" <<EOF
[Desktop Entry]
Type=Application
Name=HOI4
Exec=$LAUNCH_SH
Icon=$GAME_DIR/assets/game-icon.png
Terminal=false
EOF
  chmod +x "$DESKTOP_ICON"
  # 面板 launcher（XFCE 面板图标，实测可用，绕开桌面图标的 file-manager bug）
  mkdir -p "$PANEL_DIR"
  cat > "$PANEL_ICON" <<EOF
[Desktop Entry]
Name=HOI4
Comment=Hearts of Iron IV
Exec=$LAUNCH_SH
Icon=$GAME_DIR/assets/game-icon.png
Terminal=false
StartupNotify=true
Type=Application
EOF
  # 把 plugin-23 注册进面板并放最前（直接改 XML，再重启 xfconfd 生效）
  python3 - "$XFCONF_XML" <<'PY'
import sys,re,os
p=sys.argv[1]
if not os.path.exists(p):
    sys.exit(0)
s=open(p).read()
# 确保 plugin-23 launcher 定义存在
if 'name="plugin-23"' not in s:
    s=s.replace('</channel>','''    <property name="plugin-23" type="string" value="launcher">
      <property name="items" type="array">
        <value type="string" value="17964641002.desktop"/>
      </property>
    </property>
  </property>
</channel>''',1)
    # 修正上面多出来的 </property>（原 </property> of plugins）
    s=s.replace('    </property>\n  </property>\n</channel>','  </property>\n</channel>',1)
# 把 23 放进 plugin-ids 最前
m=re.search(r'(<property name="plugin-ids" type="array">)(.*?)(</property>)',s,re.S)
if m:
    ids=re.findall(r'value="(\d+)"',m.group(2))
    if '23' in ids: ids.remove('23')
    ids.insert(0,'23')
    block=m.group(1)+'\n'+''.join(f'        <value type="int" value="{i}"/>\n' for i in ids)+'      '+m.group(3)
    s=s[:m.start()]+block+s[m.end():]
open(p,'w').write(s)
print("  面板配置已写入（plugin-23 置顶）")
PY
  chown -R "$USER_NAME:$USER_NAME" "$USER_HOME/Desktop" "$USER_HOME/.config/xfce4/panel" "$XFCONF_XML" 2>/dev/null || true
  ok "启动脚本 + 桌面图标 + 面板图标已就绪"
}

# ============================================================================
# 4. 图标 D-Bus 服务（不依赖 thunar）
# ============================================================================
do_service(){
  log "配置图标 D-Bus 服务..."
  cat > "$ICON_SVC" <<'PY'
#!/usr/bin/env python3
"""最小 FileManager1 D-Bus 服务，满足 xfdesktop 启动桌面图标的依赖，不依赖 thunar。"""
import dbus, dbus.service
from dbus.mainloop.glib import DBusGMainLoop
from gi.repository import GLib
DBusGMainLoop(set_as_default=True)
class FM1(dbus.service.Object):
    def __init__(self):
        bus=dbus.SessionBus()
        name=dbus.service.BusName('org.freedesktop.FileManager1',bus=bus)
        super().__init__(name,'/org/freedesktop/FileManager1')
    @dbus.service.method('org.freedesktop.FileManager1',in_signature='asas',out_signature='')
    def ShowFolders(self,u,s): pass
    @dbus.service.method('org.freedesktop.FileManager1',in_signature='asas',out_signature='')
    def ShowItems(self,u,s): pass
    @dbus.service.method('org.freedesktop.FileManager1',in_signature='sasas',out_signature='')
    def ShowItemProperties(self,i,u,s): pass
FM1(); GLib.MainLoop().run()
PY
  cat > "$ICON_SVC_SH" <<EOF
#!/bin/bash
export DISPLAY=:0 XDG_RUNTIME_DIR=$RDIR DBUS_SESSION_BUS_ADDRESS=unix:path=$RDIR/bus
if ! dbus-send --session --dest=org.freedesktop.DBus --type=method_call --print-reply \\
  /org/freedesktop/DBus org.freedesktop.DBus.ListNames 2>/dev/null | grep -q FileManager1; then
  setsid python3 "$ICON_SVC" >/tmp/hoi4_icon_service.log 2>&1 < /dev/null &
fi
EOF
  chmod +x "$ICON_SVC" "$ICON_SVC_SH"
  chown -R "$USER_NAME:$USER_NAME" "$ICON_SVC" "$ICON_SVC_SH"
  # 挂到桌面启动脚本（幂等）
  if [ -f /home/kali/start_xfce_anland5.sh ] && ! grep -q 'start_hoi4_icon_service' /home/kali/start_xfce_anland5.sh; then
    sed -i '/log "desktop: kwin=/i su - kali -c "DISPLAY=:\\$XNUM XDG_RUNTIME_DIR=\\$RDIR DBUS_SESSION_BUS_ADDRESS=unix:path=\\$RDIR/bus '"$ICON_SVC_SH"' start" >/dev/null 2>&1' /home/kali/start_xfce_anland5.sh
  fi
  # 标记桌面图标 trusted（以 kali 用户）
  su - "$USER_NAME" -c "DISPLAY=:0 XDG_RUNTIME_DIR=$RDIR DBUS_SESSION_BUS_ADDRESS=unix:path=$RDIR/bus gio set '$DESKTOP_ICON' metadata::trusted true" 2>/dev/null || true
  su - "$USER_NAME" -c "$ICON_SVC_SH" 2>/dev/null
  sleep 2
  if su - "$USER_NAME" -c "DISPLAY=:0 XDG_RUNTIME_DIR=$RDIR DBUS_SESSION_BUS_ADDRESS=unix:path=$RDIR/bus dbus-send --session --dest=org.freedesktop.DBus --type=method_call --print-reply /org/freedesktop/DBus org.freedesktop.DBus.ListNames 2>/dev/null" | grep -q FileManager1; then
    ok "FileManager1 服务已启动"
  else
    warn "FileManager1 未启动（桌面会话可能未就绪，可稍后手动运行 $ICON_SVC_SH）"
  fi
}

# ============================================================================
# 5. 体检
# ============================================================================
do_check(){
  log "=== 环境体检 ==="
  echo "  游戏本体: $([ -x "$GAME_BIN" ] && echo "OK $GAME_BIN" || echo "缺失！")"
  echo "  DLC 数量: $(ls -d "$GAME_DIR"/dlc/*/ 2>/dev/null | wc -l)"
  echo "  box64:    $($BOX64 -v 2>&1 | head -1)"
  echo "  X 显示:   $(DISPLAY=:0 xdpyinfo 2>/dev/null | head -1 || echo '不可用')"
  echo "  桌面进程: $(ps -eo cmd | grep -c '[x]fdesktop --disable') 个 xfdesktop / $(ps -eo cmd | grep -c '[x]fce4-panel') 个 panel"
  echo "  GUI 缩放: $(grep -o 'gui_scale=[0-9.]*' "$CONF_DIR/settings.txt" 2>/dev/null)"
  echo "  全屏:     $(grep -o 'fullScreen=[a-z]*' "$CONF_DIR/settings.txt" 2>/dev/null)"
  echo "  语言:     $(grep -o 'value="[^"]*"' "$CONF_DIR/pdx_settings.txt" 2>/dev/null | head -1)"
  echo "  DynaCache: $(du -sh "$CACHE_DIR" 2>/dev/null | cut -f1)"
  echo "  图标服务: $(su - "$USER_NAME" -c "DISPLAY=:0 XDG_RUNTIME_DIR=$RDIR DBUS_SESSION_BUS_ADDRESS=unix:path=$RDIR/bus dbus-send --session --dest=org.freedesktop.DBus --type=method_call --print-reply /org/freedesktop/DBus org.freedesktop.DBus.ListNames 2>/dev/null" 2>/dev/null | grep -q FileManager1 && echo ON || echo OFF)"
  echo "  游戏进程: $(ps -eo cmd | grep -c '[/]opt/hoi4/hoi4') 个"
}

# ============================================================================
# 6. 启动 / 停止游戏
# ============================================================================
do_start(){
  log "启动游戏..."
  su - "$USER_NAME" -c "$LAUNCH_SH" >/tmp/hoi4_launch.log 2>&1 &
  sleep 8
  if ps -eo cmd | grep -q '[/]opt/hoi4/hoi4'; then
    ok "游戏已启动（窗口：$(DISPLAY=:0 xwininfo -root -tree 2>/dev/null | grep -o 'Hearts of Iron IV' | head -1)）"
  else
    warn "游戏未能启动，查看 /tmp/hoi4_launch.log"
  fi
}
do_stop(){
  log "停止游戏..."
  ps -eo pid,cmd | grep '[/]opt/hoi4/hoi4' | awk '{print $1}' | xargs -r kill -9 2>/dev/null
  sleep 2
  ok "游戏已停止"
}

# ============================================================================
# 主入口
# ============================================================================
case "${1:-check}" in
  all)      do_install; do_config; do_launcher; do_service; do_check ;;
  check)    do_check ;;
  install)  do_install ;;
  config)   do_config ;;
  launcher) do_launcher ;;
  service)  do_service ;;
  start)    do_start ;;
  stop)     do_stop ;;
  *) echo "用法: $0 {all|check|install|config|launcher|service|start|stop}"; exit 1 ;;
esac
