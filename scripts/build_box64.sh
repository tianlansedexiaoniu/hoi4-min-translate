#!/bin/bash
# ============================================================================
# build_box64.sh — 从源码编译 box64 v0.4.5 (ARM_DYNAREC=ON)
# ----------------------------------------------------------------------------
# 背景：
#   box64 v0.4.3 在长时间运行 HOI4 时不稳定，v0.4.5 已验证稳定。
#
# 关键坑（务必照做，否则编译出来的二进制又慢又没用）：
#   1. 必须 -DARM_DYNAREC=ON —— 漏了就是纯解释器，慢 5-10 倍，加载巨慢。
#   2. Python 3.14 下 wrappedlibpython.c 有一堆类型错误，必须 patch 掉
#      CMakeLists.txt 里 python wrapper 的编译条件（HOI4 不需要 python wrapper）。
#   3. 不要 STATICBUILD=ON —— 静态链接内置 glibc，加载 HOI4 动态库会失败
#      ("Error: Loading needed libs")，必须动态链接。
#
# 用法：bash build_box64.sh [源码目录，默认 /tmp/box64-latest]
# 产出：<源码目录>/build-dyn2/box64 —— 复制到 /usr/bin/box64 即可
# ============================================================================
set -e

SRC="${1:-/tmp/box64-latest}"

log(){ echo -e "\033[1;34m==>\033[0m $*"; }

log "源码目录: $SRC"
if [ ! -f "$SRC/CMakeLists.txt" ]; then
  log "未找到源码，先 clone（用 gh-proxy 镜像）"
  rm -rf "$SRC"
  git clone --depth 1 "https://gh-proxy.com/https://github.com/ptitSeb/box64.git" "$SRC"
fi

cd "$SRC"
VER=$(grep -E "BOX64_MAJOR|BOX64_MINOR|BOX64_REVISION" src/box64version.h | awk '{print $3}' | tr '\n' '.' | sed 's/\.$//')
log "box64 版本: $VER （需要 >= 0.4.5）"

# patch: 跳过 python wrapper（Python 3.14 不兼容，HOI4 不需要）
log "patch CMakeLists.txt 跳过 python wrapper"
cp -n CMakeLists.txt CMakeLists.txt.bak_python 2>/dev/null || true
LINE=$(grep -n "NOT STATICBUILD AND (ARM_DYNAREC" CMakeLists.txt | head -1 | cut -d: -f1)
if [ -n "$LINE" ]; then
  sed -i "${LINE}s|.*|if(FALSE) # skip python wrapper (Python 3.14 incompat, HOI4 does not need it)|" CMakeLists.txt
fi

# 配置：动态链接 + Dynarec
log "cmake 配置（ARM_DYNAREC=ON, STATICBUILD=OFF）"
rm -rf build-dyn2
mkdir build-dyn2 && cd build-dyn2
cmake .. -DCMAKE_BUILD_TYPE=Release -DARM_DYNAREC=ON

echo "=== 确认配置 ==="
grep -iE "ARM_DYNAREC|STATICBUILD" CMakeCache.txt | head -4
echo "python wrapper 引用数（应为 0）: $(grep -c 'wrappedlibpython' Makefile 2>/dev/null || echo 0)"

# 编译
log "编译（make -j4）"
make -j4

echo "=== 验证产物 ==="
./box64 -v | head -1
file ./box64

log "完成。安装：cp -a /usr/bin/box64 /usr/bin/box64.bak && cp $SRC/build-dyn2/box64 /usr/bin/box64 && chmod 755 /usr/bin/box64"
