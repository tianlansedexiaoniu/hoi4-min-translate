# Anland 5.x + XFCE 完整部署方案

本目录包含从零复现 Anland 5 + XFCE 桌面的全部材料。

## 文件结构
```
Anland5完整部署方案/
├─ 完整部署文档.md          ← 主文档：从安装模块到 GPU 到应用层，全细节可复现
├─ README.md                ← 本文件
├─ scripts/
│  ├─ deploy_all.sh         ← 从零部署一键脚本（chroot 内 root 运行）
│  ├─ android_side.sh       ← Android 侧准备脚本（root shell 运行，无需 telnet）
│  ├─ start_xfce_anland5.sh ← 桌面启动脚本
│  ├─ restart_anland5.sh    ← 一键重启脚本（chroot 侧，日常使用）
│  ├─ build.sh              ← KWin/Xwayland 补丁编译脚本
│  ├─ kwin.patch            ← KWin AnlandBackend 补丁
│  ├─ xwayland.patch        ← Xwayland kgsl GBM 补丁
│  ├─ start_hoi4_icon_service.sh / hoi4_icon_service.py / hoi4.sh / hoi4.desktop
│  │                        ← HOI4 桌面图标相关（可选）
├─ kwin-overlay/anland/     ← AnlandBackend 完整源码（编译用）
└─ prebuilt_debs/           ← 预编译 .deb（KWin + Xwayland，免编译）
```

## 快速开始
1. 手机装好 KernelSU 模块 anland-daemon + Anland 5.24 APK（见文档第二、三节）
2. chroot 内运行：`bash /sdcard/Anland5完整部署方案/scripts/deploy_all.sh`
3. Android root shell（adb/KernelSU，无需 telnet）运行：
   `sh /sdcard/Anland5完整部署方案/scripts/android_side.sh`
4. chroot 内运行 `/restart_anland5.sh` 启动桌面

## 日常重启桌面（两步，无 telnet）
1. Android root shell：`sh /sdcard/Anland5完整部署方案/scripts/android_side.sh`
2. chroot 内：`/restart_anland5.sh`（约 15 秒）

详细原理与故障排查见《完整部署文档.md》。
