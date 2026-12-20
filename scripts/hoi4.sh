#!/bin/bash
# HOI4 启动脚本 —— 固定以 kali 用户运行
# 关键：游戏必须以 kali 用户跑，HOME=/home/kali，这样存档/配置/音频统一在
# kali 家目录，不会因 root 与 XDG_DATA_HOME 不一致导致存档"消失"。
# 从任何用户（root 或桌面图标）调用都会自动切到 kali 执行。
if [ "$(id -un)" != "kali" ]; then
  exec su - kali -c "env DISPLAY=:0 XDG_RUNTIME_DIR=/run/user/100000 PULSE_SERVER=unix:/run/user/100000/pulse/native bash /home/kali/hoi4.sh"
fi

cd "/home/kali/hoi4run"
export HOME=/home/kali
export DISPLAY=:0 XDG_RUNTIME_DIR=/run/user/100000
export PULSE_SERVER=unix:/run/user/100000/pulse/native
# HOME 与 XDG 统一指向 kali 家目录，存档落在 ~/.local/share/Paradox Interactive/.../save games
export XDG_DATA_HOME=/home/kali/.local/share XDG_CACHE_HOME=/home/kali/.cache
export BOX64_LD_LIBRARY_PATH=/usr/x86_64-linux-gnu/lib:/opt/hoi4
# box64 v0.4.5 (ARM_DYNAREC=ON，含死锁修复)
# 参数由 ~/.box64rc 的 [hoi4] 段控制（FORWARD=1024），不要加 BOX64_DYNAREC_PURGE/MALLOC_ARENA_MAX
exec /usr/bin/box64 /opt/hoi4/hoi4 -dx11
