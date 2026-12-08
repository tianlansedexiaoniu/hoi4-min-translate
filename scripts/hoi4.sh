#!/bin/bash
cd "/home/kali/hoi4run"
export DISPLAY=:0 XDG_RUNTIME_DIR=/run/user/100000
export XDG_DATA_HOME=/home/kali/.local/share XDG_CACHE_HOME=/home/kali/.cache
export BOX64_LD_LIBRARY_PATH=/usr/x86_64-linux-gnu/lib:/opt/hoi4
exec /usr/bin/box64 /opt/hoi4/hoi4 -dx11
