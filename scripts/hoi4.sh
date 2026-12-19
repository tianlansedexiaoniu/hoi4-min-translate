#!/bin/bash
cd "/home/kali/hoi4run"
export DISPLAY=:0 XDG_RUNTIME_DIR=/run/user/100000
export XDG_DATA_HOME=/home/kali/.local/share XDG_CACHE_HOME=/home/kali/.cache
export BOX64_LD_LIBRARY_PATH=/usr/x86_64-linux-gnu/lib:/opt/hoi4
# box64 v0.4.5 (ARM_DYNAREC=ON)。必须用带 Dynarec 的版本：
# 自编译若漏 -DARM_DYNAREC=ON 会变成纯解释器（慢 5-10 倍）。
# 不要加 BOX64_DYNAREC_PURGE（加载存档时巨慢）或 MALLOC_ARENA_MAX（无效）。
exec /usr/bin/box64 /opt/hoi4/hoi4 -dx11
