# 手机玩 HOI4 · 完整部署指南

> 在 Android 手机上通过 Anland 5 把 Kali chroot 的 XFCE 桌面串流成本地窗口，再用 box64 转译运行 x86-64 版《钢铁雄心 4》（HOI4 1.19.2），实现横屏、GPU 硬件加速、简体中文的手机游玩体验。
>
> - **目标设备**：小米 15（SM8750 / Adreno 830 / GKI 6.6 / KernelSU / Android 15）
> - **目标效果**：横屏 2670×1200、GPU 硬件加速、窗口装饰、任务栏、桌面图标、鼠标键盘可用
> - **游戏版本**：HOI4 1.19.2（jc141 repack，appid 394360，内置 Goldberg Steam Emulator + 42 个 DLC）

---

## 目录

1. [架构总览](#一架构总览先理解再动手)
2. [前置条件](#二前置条件)
3. [Android 侧：安装 Anland 环境](#三android-侧安装-anland-环境)
4. [Kali chroot 侧：安装桌面底座](#四kali-chroot-侧安装桌面底座)
5. [一键部署](#五一键部署-deploy_allsh)
6. [安装与配置 HOI4](#六安装与配置-hoi4)
7. [完整复现顺序](#七完整复现顺序)
8. [日常使用](#八日常使用)
9. [已知限制与故障排查](#九已知限制与故障排查)
10. [文件清单](#十文件清单)

---

## 一、架构总览（先理解再动手）

```
[Android 手机]
  ├─ KernelSU 模块 anland-daemon  →  display_daemon（/data/local/tmp/display_daemon.sock）
  │     把 Linux 的显示帧 / 输入通过 socket 桥接到 Android
  ├─ Anland app（com.anland.consumer, v5.24）→  连接 daemon，把画面显示成 Android 窗口
  │     强制横屏 screen_orientation=landscape
  └─ Kali chroot（/data/local/nhsystem/kali-arm64）
        ├─ /run/display.sock  ←  bind mount 自 Android 的 display_daemon.sock
        ├─ KWin 6.7.4（打 AnlandBackend 补丁）= Wayland compositor
        │     ├─ 通过 AnlandBackend 连 daemon，把桌面渲染进共享 buffer
        │     └─ 启动 Xwayland（--xwayland）给 X11 应用用
        ├─ Xwayland 24.1.15（打 kgsl GBM 补丁）→  X 屏幕 :0（2670×1200）
        ├─ XFCE：xfdesktop（桌面图标）+ xfce4-panel（任务栏）
        ├─ Mesa 26.1.6（kgsl / turnip）= GPU 硬件加速
        └─ HOI4 1.19.2（x86-64 ELF）→ 由 box64 v0.4.5 Dynarec 转译执行
```

### 四个关键成功要素（缺一不可）

| 要素 | 原因 | 不满足的后果 |
|---|---|---|
| **KWin 必须打补丁**（加 AnlandBackend） | 原版 KWin 不认识 Anland 的显示协议 | 桌面无法渲染 |
| **Xwayland 必须打补丁**（kgsl GBM NULL main_dev fallback） | Adreno/kgsl 环境下原版起不来 | Xwayland 不启动，只有 KWin |
| **daemon socket 必须 bind mount 进 chroot** | KWin 通过 `/run/display.sock` 连接 daemon | KWin 一直卡在 "waiting for display daemon" |
| **Anland app 必须保持前台 / 白名单** | 被 Android 冻结（do_freezer_trap）会中断桥接 | KWin 卡住、Xwayland 不启动 |

### 重要前提

所谓「Linux native」只是**不需要 Wine**，HOI4 的二进制仍是 x86-64，**必须靠 box64 转译**才能在这台 aarch64 手机上运行。这是理解后续一切性能现象的基础。

---

## 二、前置条件

1. 手机已 root（KernelSU），Kali chroot 已安装，可用 `su` / `chroot` 进入。
2. Android 侧已启用 KernelSU 的 overlayfs / module 支持。
3. Kali chroot 内能联网（apt）。
4. 已有一个可用的 Android root shell（`adb shell` 或 KernelSU 自带终端均可，**无需 telnet**）。
5. 解压本压缩包，得到 `手机玩HOI4先行测试版/` 文件夹。下文把它的实际路径记为 `<部署文件夹>`（例如 `/sdcard/手机玩HOI4先行测试版`）。

> 脚本会自动定位自身所在目录，**文件夹可以放在任意位置、改成任意名字**，无需修改脚本里的路径。

---

## 三、Android 侧：安装 Anland 环境

> 以下操作在 **Android 侧**完成。模块与 APK 无法在 chroot 内安装，需单独处理。

### 3.1 安装 Anland daemon 模块（KernelSU）

模块目录：`/data/adb/modules/anland-daemon/`

| 文件 | 作用 |
|---|---|
| `display_daemon` | daemon 二进制 |
| `module.prop` | 模块描述 |
| `service.sh` | 开机自启脚本，启动 display_daemon |
| `sepolicy.rule` | SELinux 规则（允许 socket / 设备访问） |

安装步骤：

```bash
# 1) 把模块放到 /data/adb/modules/anland-daemon/（KernelSU 管理器刷入 zip，或直接复制）
# 2) 设置权限
chmod 755 /data/adb/modules/anland-daemon/display_daemon \
          /data/adb/modules/anland-daemon/service.sh
# 3) 重启手机让 KernelSU 加载模块
# 4) 验证
ps -A | grep display_daemon          # 应看到 root ... display_daemon
ls -l /data/local/tmp/display_daemon.sock   # 应看到 srwxrwxrwx
```

手动启动 daemon（重启后或调试时）**必须用 setsid 脱离会话**，否则 shell 退出会把它一起杀掉：

```bash
setsid /data/adb/modules/anland-daemon/display_daemon \
  /data/local/tmp/display_daemon.sock </dev/null >/dev/null 2>&1 &
```

daemon 每次重启会重建 socket（inode 变化），chroot 里的 bind mount 会失效，必须重新映射：

```bash
busybox umount /data/local/nhsystem/kali-arm64/run/display.sock 2>/dev/null
busybox mount --bind /data/local/tmp/display_daemon.sock \
  /data/local/nhsystem/kali-arm64/run/display.sock
```

### 3.2 安装 Anland 5.24 APK 并配置

1. APK：`/sdcard/Download/Anland-v5.24.apk`，安装：`pm install -r /sdcard/Download/Anland-v5.24.apk`
2. 打开 app 进入设置，确认：
   - **Screen orientation = landscape**（强制横屏），对应 `/data/data/com.anland.consumer/shared_prefs/anland_settings.xml`：
     ```xml
     <string name="screen_orientation">landscape</string>
     ```
   - **Touchpad Mode = 关闭**（`touchpad_mode=false` 或不存在）；开启会导致触控完全失效
3. 加入省电白名单防冻结：
   ```bash
   dumpsys deviceidle whitelist +com.anland.consumer
   ```
4. 每次桌面启动前确保 app 在前台且未被冻结：
   ```bash
   ps -A | grep com.anland.consumer
   # do_epoll_wait = 正常；do_freezer_trap = 被冻结，需 force-stop 后重开
   am force-stop com.anland.consumer
   monkey -p com.anland.consumer -c android.intent.category.LAUNCHER 1
   ```

### 3.3 Android 侧一键脚本

上面的"启动 daemon + 映射 socket + 唤醒 app"已封装成一个脚本，日常只需运行它（在 Android root shell 中）：

```bash
sh /sdcard/<部署文件夹>/scripts/android_side.sh
```

它做三件事：启动 display_daemon → 把 socket bind mount 进 chroot → 唤醒被冻结的 Anland app 并加白名单。这一步同时解决 "waiting for display daemon" 的顽疾。

---

## 四、Kali chroot 侧：安装桌面底座

> 以下操作在 **Kali chroot 内**完成。

### 4.1 安装基础包

```bash
apt-get update
apt-get install -y dbus x11-xserver-utils x11-utils xdotool \
  xfce4 xfce4-panel thunar python3-dbus gir1.2-glib-2.0
```

### 4.2 GPU / Mesa 配置（硬件加速）

本机使用 **Mesa 26.1.6**（含 kgsl/turnip 驱动）：

```
ii  libgl1-mesa-dri:arm64   26.1.6-1
ii  mesa-vulkan-drivers      26.1.6-1
```

KWin 启动时的 GPU 环境变量（已固化进启动脚本）：

```
MESA_LOADER_DRIVER_OVERRIDE=kgsl
GALLIUM_DRIVER=kgsl
FD_FORCE_KGSL=1
VK_ICD_FILENAMES=/usr/share/vulkan/icd.d/freedreno_icd.aarch64.json
ANLAND_SKIP_IMPLICIT_SYNC_WAIT=1
ANLAND_DRM_DEVICE=/dev/dri/renderD128
```

> **无害警告**：KWin 日志里的 `MESA: error: kgsl_pipe_get_param:109: invalid param id: 14` 与 `kwin_vulkan: Device Adreno misses required Vulkan extensions` 不影响桌面渲染，只要能看到画面即可。

### 4.3 打补丁的 KWin + Xwayland（二选一）

**方案 A：直接安装预编译 .deb（推荐，省去编译）**

```bash
dpkg -i /sdcard/<部署文件夹>/prebuilt_debs/*.deb
```

包含：
```
kwin-common_6.7.4-2_arm64.deb      kwin-data_6.7.4-2_all.deb
kwin-dev_6.7.4-2_arm64.deb         kwin-wayland_6.7.4-2_arm64.deb
libkwin6_6.7.4-2_arm64.deb         xwayland_24.1.15-1_arm64.deb
```

**方案 B：从源码编译**

| 补丁文件 | 作用 |
|---|---|
| `kwin.patch` | 给 KWin 加 `BackendType::Anland` 支持（AnlandBackend） |
| `xwayland.patch` | kgsl GBM：NULL main_dev fallback + implicit-modifier wl_buffer 创建 |
| `kwin-overlay/anland/` | AnlandBackend 完整源码 overlay（含 libdisplay_producer） |

直接编译：

```bash
# 手动摆好源码树overlay，再运行 build.sh
mkdir -p /tmp/anland-build/kwin/src/backends
cp -a /sdcard/<部署文件夹>/kwin-overlay/anland /tmp/anland-build/kwin/src/backends/
cp -a /sdcard/<部署文件夹>/scripts/build.sh \
      /sdcard/<部署文件夹>/scripts/kwin.patch \
      /sdcard/<部署文件夹>/scripts/xwayland.patch /tmp/anland-build/
cd /tmp/anland-build && ANLAND_INSTALL=1 bash build.sh
```

> **重要**：`libkwin.so.6.7.4` 是核心。原始备份在 `/root/libkwin.so.6.7.4.bak（你的备份）`，当前安装的是"拖动不卡顿版"（touch + pointer 同时发）。如需恢复：`cp /root/libkwin.so.6.7.4.bak（你的备份） /usr/lib/aarch64-linux-gnu/libkwin.so.6.7.4 && ldconfig`。

### 4.4 显示与光标配置

KWin 配置 `/home/kali/.config/kwinrc`（属主 kali）：

```ini
[org.kde.kdecoration2]
Library=org.kde.breeze
Theme=Breeze

[Windows]
BorderSize=Normal
```
> `breeze` 装饰插件必须先装好，否则窗口没有最小化/最大化按钮、拖不动。KWin 启动会重写此文件，所以启动脚本每次都会重新写入。

光标配置 `/home/kali/.config/kcminputrc`（属主 kali）：

```ini
[Mouse]
cursorTheme=Adwaita
cursorSize=24
```
> **已知的坑**：HOI4 会修改默认 X 光标导致指针消失。启动脚本里已固化 `xsetroot -cursor_name left_ptr` 自动修复。

2x 缩放：XFCE 用 2x 缩放（KWin output scale 保持 1.0）。启动脚本里设置 xsettings `/GDK/WindowScalingFactor=2`、`/Xft/DPI=192`、`GDK_SCALE=2`、`xrdb` 合并 `Xft.dpi: 192`。

### 4.5 桌面启动脚本做了什么

`start_xfce_anland5.sh`（chroot 内以 root 运行）核心步骤：

1. 确认 `/run/display.sock` 映射存在
2. 清理旧图形进程（kwin / xfdesktop / panel / Xwayland）与 X 锁文件
3. 启动 / 修复 system + session D-Bus（session bus 必须真正可用，死 socket 会被检测并重建）
4. 写 kwinrc（装饰配置）
5. 用 `env -i` 干净环境启动 `kwin_wayland --xwayland`（带 GPU + Anland + 光标环境变量）
6. 等待 Xwayland 的 X0 socket 出现
7. `xhost +local:` 授权 + `xsetroot -cursor_name left_ptr` 设置指针
8. 设置 xsettings 2x 缩放，启动 xfdesktop + xfce4-panel（带重试）
9. 启动 HOI4 图标 D-Bus 服务
10. `wait $KWIN_PID` 保持脚本存活

---

## 五、一键部署（deploy_all.sh）

把第四节的 chroot 侧工作一次性做完。在 **Kali chroot 内以 root 运行**：

```bash
bash /sdcard/<部署文件夹>/scripts/deploy_all.sh
```

**★ 本工具完成除 HOI4 游戏本体（11GB）之外的全部配置**。它做 7 件事：

| 阶段 | 内容 |
|---|---|
| 1/7 | 安装 chroot 依赖包（dbus / xfce4 / xdotool / PipeWire 音频栈 / breeze 等） |
| 2/7 | 检查 GPU 环境（`/dev/dri/renderD128` + Mesa 驱动） |
| 3/7 | 安装打补丁的 KWin + Xwayland（优先预编译 .deb，否则触发 build.sh 编译） |
| 4/7 | 写 KWin 装饰 / 光标 / box64 转译优化（`FORWARD=1024`）配置 |
| 5/7 | 安装全部脚本：`start_xfce_anland5.sh`、`restart_anland5.sh`（含 `/` 和 `/sdcard/` 副本）、图标服务、`hoi4.sh`、`install_hoi4.sh`、`hoi4.desktop` |
| 6/7 | 安装 box64 v0.4.5（Dynarec + 死锁修复，预编译免编译） |
| 7/7 | 打印 Android 侧步骤 + **HOI4 游戏文件放置路径提示** |

最后一步会明确提示：把 HOI4 1.19.2 游戏目录放到 `/opt/hoi4`（即 `/opt/hoi4/hoi4` 存在、42 DLC 完整），或设 `SRC_GAME=/你的/游戏源路径` 后运行 `install_hoi4.sh install`。游戏配置（全屏/中文/UI 1.6x）用 `install_hoi4.sh config`。

---

## 六、安装与配置 HOI4

### 6.1 环境构成

| 项 | 值 |
|---|---|
| 宿主 | Android 15 内核，8 核 aarch64，10 GiB RAM + 11 GiB zram |
| 系统 | Kali GNU/Linux Rolling arm64 |
| 桌面 | Anland5：KWin(wayland) + Xwayland + XFCE 4 |
| 转译 | box64 **v0.4.5 + Dynarec**（`prebuilt_box64/`，见下文） |
| 游戏 | HOI4 1.19.2 MULTi10，x86-64 Linux native（jc141 repack） |
| DRM | 内置 Goldberg Steam Emulator |
| 游戏目录 | `/opt/hoi4`（11 GB，42 个 DLC） |
| 游戏源 | `/sdcard/hoi4-src/pkg/opt/hoi4（你的游戏源）`（完整副本，用于恢复） |

### 6.2 一键安装脚本

把 `install_hoi4.sh`、`hoi4.sh`、`hoi4_icon_service.py`、`start_hoi4_icon_service.sh` 与 `config/` 放到对应位置后，在 **chroot 内以 root 运行**：

```bash
# 全流程安装 + 配置（幂等，可重复运行，推荐）
bash /home/kali/install_hoi4.sh all

# 日常体检（不改任何东西）
bash /home/kali/install_hoi4.sh check

# 启动 / 停止游戏
bash /home/kali/install_hoi4.sh start
bash /home/kali/install_hoi4.sh stop
```

单项操作：`install`（恢复游戏本体）、`config`（写配置）、`launcher`（重建启动脚本+面板图标）、`service`（图标 D-Bus 服务）。

> **安全约定**：脚本只操作游戏相关路径，**绝不修改 zram / swappiness / sysctl / 内核参数**。

### 6.3 游戏本体与 DLC

- 检查 `/opt/hoi4/hoi4` 是否存在且完整；缺失则从 `/sdcard/hoi4-src/pkg/opt/hoi4（你的游戏源）` 恢复（11 GB）；源也没有时尝试从 `/sdcard/hoi4-src/hearts-of-iron-iv_1.19.2_amd64.deb` 用 `dpkg-deb -x` 解包。
- **注意**：`/opt/hoi4` 有时会被清空，只剩 `path/relative/to/dll/394360/` 这种空目录（Goldberg 生成物），此时必须恢复。
- **DLC 有 42 个**：**不要禁用全部 DLC**，会导致装备图形数据库错误（`GER_super_heavy_armor_entity` 等缺失，error.log 暴涨到 250 KB）。

### 6.4 游戏配置（全屏 + 中文 + UI 缩放）

配置文件目录：`/home/kali/.local/share/Paradox Interactive/Hearts of Iron IV/`

| 文件 | 作用 | 关键设置 |
|---|---|---|
| `settings.txt` | 图形 / UI | `size=2670x1200`、`fullScreen=yes`、`borderless=yes`、`gui_scale=1.6`、`shadows=no`、`multi_sampling=0` |
| `pdx_settings.txt` | 语言 | `l_simp_chinese` |
| `GSE Saves/settings/configs.user.ini` | Goldberg 语言 | `language=schinese` |

`settings.txt` 关键段落：

```ini
language="l_simp_chinese"
graphics={
    size={ x=2670 y=1200 }
    min_gui={ x=1280 y=720 }
    gui_scale=1.600000
    fullScreen=yes
    borderless=yes
    shadows=no
    multi_sampling=0
    vsync=yes
}
```

> **坑**：游戏退出时会把当前显示模式**回写**到 `settings.txt`。若用窗口模式启动过，退出后会被覆盖成 `fullScreen=no`。解决：保持全屏启动，或重新跑 `install_hoi4.sh config`。
>
> **UI 缩放**：`gui_scale` 实测 1.2 / 1.3 / 1.6 都可，当前用 1.6。

> **★ 存档路径（固定运行用户）**：`hoi4.sh` 固定以 **kali 用户**运行（从 root 调用会自动 `su - kali`），HOME=/home/kali，XDG_DATA_HOME=/home/kali/.local/share。存档统一落在：
> `/home/kali/.local/share/Paradox Interactive/Hearts of Iron IV/save games/`
> **不要以 root 直接跑游戏**——否则 HOME=/root，存档会写到 `/root/.local/share/...`，而游戏界面读的是 kali 目录，表现为"存档保存后消失"。若曾有存档写进 root 目录，复制过来即可：`cp /root/.local/share/Paradox Interactive/Hearts of Iron IV/save games/*.hoi4 /home/kali/.local/share/Paradox Interactive/Hearts of Iron IV/save games/`。

### 6.5 box64 版本要求与转译优化（重要）

**必须用 box64 v0.4.5 + Dynarec**。旧版 v0.4.3 在长时间挂机时会死锁，已验证 v0.4.5 稳定。

- 预编译二进制：`prebuilt_box64/box64_v0.4.5_dynarec`（免编译直接装到 `/usr/bin/box64`）
- 自编译：`scripts/build_box64.sh`（三个坑：必须 `ARM_DYNAREC=ON`、跳过 python wrapper、不要静态链接）
- **转译优化**：`~/.box64rc` 里设 `[hoi4] BOX64_DYNAREC_FORWARD=1024`——HOI4 这类策略/模拟负载实测时间流速大幅提升（比肩电脑），是唯一验证有效且低风险的优化项。deploy_all.sh 会自动写入。
- 其余参数保持默认：`CALLRET=2`（已默认最优）、`BIGBLOCK=2`（=3 实测更慢）、`SAFEFLAGS=1`（=0 有静默算错风险）
- **不要**加 `BOX64_DYNAREC_PURGE`（加载巨慢）或 `MALLOC_ARENA_MAX`（无效）
- `DynaCache=1`（缓存落盘）在 `/home/kali/.cache/box64`，保留可加速转译；改 FORWARD 后缓存 hash 变化，首次加载会重新生成

游戏启动脚本 `/home/kali/hoi4.sh`：

```bash
#!/bin/bash
cd "/home/kali/hoi4run"
export DISPLAY=:0 XDG_RUNTIME_DIR=/run/user/100000
export XDG_DATA_HOME=/home/kali/.local/share XDG_CACHE_HOME=/home/kali/.cache
export BOX64_LD_LIBRARY_PATH=/usr/x86_64-linux-gnu/lib:/opt/hoi4
exec /usr/bin/box64 /opt/hoi4/hoi4 -dx11
```

### 6.6 启动器与图标（三个入口）

1. **面板图标（推荐，实测可用）**：XFCE 面板 launcher 插件 `plugin-23`，配置在 `/home/kali/.config/xfce4/panel/launcher-23/17964641002.desktop`，`Exec=/home/kali/hoi4.sh`，已注册到 `xfce4-panel.xml` 的 `plugin-ids`。
2. **桌面图标**：`/home/kali/Desktop/hoi4.desktop`，最简格式，已标记 `metadata::trusted=true`。
3. **命令行**：`bash /home/kali/install_hoi4.sh start`。

**核心坑 —— 桌面图标双击报 `requires a file manager service`**：

- 原因：xfdesktop 双击 .desktop 时需要 `org.freedesktop.FileManager1` D-Bus 服务，而该环境没有文件管理器常驻。
- 解决：`service` 阶段用 Python 提供最小 FileManager1 服务（`hoi4_icon_service.py`，不依赖 thunar），并挂到 `start_xfce_anland5.sh` 开机自启。
- 另外：xfconf 改配置后必须**重启 xfconfd**（`pkill -x xfconfd`）才会重载，否则读的是内存缓存。
- 面板 launcher 走另一条路径，不受此 bug 影响，所以**推荐用面板图标**。

---

## 七、完整复现顺序

从零开始，按此顺序执行：

```
1. 安装 KernelSU 模块 anland-daemon → 重启手机
2. 安装 Anland 5.24 APK → 设置横屏 → 关 Touchpad Mode → 加白名单
3. Kali chroot：apt 装 dbus / xfce / x11-utils / xdotool / python3-dbus 等
4. 确认 Mesa 26.1.6 + /dev/dri/renderD128
5. 安装打补丁版 kwin + xwayland .deb（预编译或编译）
6. 写 kwinrc / kcminputrc（装饰 + 光标）
7. 复制 start_xfce_anland5.sh 和 restart_anland5.sh 到 /home/kali/，chmod +x
8. 部署 HOI4：bash /home/kali/install_hoi4.sh all（游戏本体 + 配置 + 图标）
9. Android root shell 跑 android_side.sh（daemon + socket + 唤醒 app）
10. chroot 内运行 /restart_anland5.sh，看到 "桌面已就绪" 即完成
11. 点面板 HOI4 图标启动游戏
```

---

## 八、日常使用

**手机每次重启后，按两步启动桌面：**

```bash
# 步骤 1 — Android root shell（adb shell / KernelSU 终端）
sh /sdcard/<部署文件夹>/scripts/android_side.sh

# 步骤 2 — chroot 内 root（约 15 秒）
/home/kali/restart_anland5.sh
# 输出：桌面已就绪: panel=... xfdesktop=...
```

**启动 / 停止游戏：**

```bash
bash /home/kali/install_hoi4.sh start
bash /home/kali/install_hoi4.sh stop
bash /home/kali/install_hoi4.sh check
```

> **注意**：`restart_anland5.sh` 会重置面板 plugin-ids，恢复桌面后需重跑 `bash /home/kali/install_hoi4.sh launcher` 把 HOI4 面板图标重新置顶。
>
> **不要用普通后台任务启动 xfdesktop / xfce4-panel** —— 任务退出时会连带杀掉整个进程组，导致 Xwayland 和 kwin 一起崩（`:0` 消失）。务必用 `restart_anland5.sh`（内部用 `setsid ... < /dev/null` 脱离会话）。

---

## 九、已知限制与故障排查

### 9.1 触控（重要限制）

原生触摸在 KWin + Xwayland + XFCE 下**无法双击 / 长按右键**，这是架构限制：

- KWin 明确拒绝把 touch 转成鼠标点击
- XWayland 不把触摸转成 ButtonPress（Ubuntu Bug 2161690）
- 现象：`xinput test-xi2` 有 TouchBegin/End，`xev -event button` 无按键

**当前状态**：拖动、任务栏点击、键盘正常；**桌面图标双击打不开**（因此推荐用面板图标或命令行启动 HOI4）。

### 9.2 性能边界

- **长时间挂机死锁（已修复）**：升级 box64 v0.4.5 + Dynarec 后解决，详见 6.5 节。
- **开局后 tick 慢**：工作集较大时换页会拖慢速度，最有效的是游戏内关部队模型/降分辨率。
- **音频**：启动脚本已加入 PipeWire 三件套（pipewire + wireplumber + pipewire-pulse）创建 Anland 虚拟音频设备。**游戏启动脚本 `hoi4.sh` 必须显式设 `PULSE_SERVER=unix:/run/user/100000/pulse/native`**——游戏以 root 运行、PipeWire 是 kali 用户的，不指定时游戏回退到 ALSA 直连硬件并失败（日志出现 `ALSA write failed`），就没声音。设了之后游戏音频流会走 `box64 → Anland remote speaker`，用 `wpctl status` 可见 `[active]` 的 output_FL/output_FR 流。
- **Mesa**：`kgsl_pipe_get_param invalid param id: 14` 是 freedreno 驱动告警，不影响启动。

### 9.3 常见故障速查表

| 现象 | 原因 | 修复 |
|---|---|---|
| KWin 一直 "waiting for display daemon" | socket 未映射或 daemon 死了 | 重跑 `android_side.sh` |
| Xwayland 不启动、只有 KWin | consumer app 被冻结 | `android_side.sh` 自动 force-stop + 重开 |
| 桌面图标全没了 | session dbus 死 socket | 启动脚本会检测并重建 session bus |
| 鼠标指针没了 | HOI4 改了默认 X 光标 | 启动脚本 `xsetroot -cursor_name left_ptr` |
| 窗口没装饰 / 拖不动 | breeze 装饰没装 | 装 breeze 装饰包，kwinrc 配 `org.kde.breeze` |
| KWin 被 Killed | 反复 kill 的残留信号 / 时序 | 彻底清理进程后重跑一键脚本 |
| 挂机后突然 100% CPU 卡死 | box64 版本过旧 | 升级 box64 v0.4.5 + Dynarec（见 6.5 节） |
| 游戏窗口回退成窗口模式 | 退出时显示模式被回写 | 保持全屏启动，或重跑 `install_hoi4.sh config` |
| 桌面图标双击报 file manager 错误 | 缺 FileManager1 D-Bus 服务 | 用面板图标，或确认图标服务已启动 |
| "screen locker is broken... ConsoleKit or LoginD needed" 锁死 | chroot 无 loginD session，`kscreenlocker_greet` 缺 QML 模块崩溃 4 次 | 启动脚本已根治：禁用屏保、清空 Lock Session 快捷键（`Meta+L`）、并 `chmod -x` 掉 greeter 二进制，让锁屏永不触发。若仍出现，重跑一键启动脚本 |

### 9.4 明确不要做的事

> **不要** `swapoff`、`drop_caches`、写 `sysctl`、修改 zram —— 有次设备重启疑似与此相关，一键脚本一律不碰这些。

---

## 十、文件清单

| 路径 | 用途 |
|---|---|
| `scripts/android_side.sh` | Android 侧一键脚本（daemon + socket + 唤醒 app） |
| `scripts/deploy_all.sh` | chroot 侧一键配置工具（装全部环境/脚本/box64，不装游戏本体，提示游戏放哪） |
| `scripts/start_xfce_anland5.sh` | 桌面主启动脚本 |
| `scripts/restart_anland5.sh` | 日常一键重启桌面 |
| `scripts/build.sh` | 从源码编译 KWin/Xwayland（可选） |
| `scripts/kwin.patch`、`scripts/xwayland.patch` | 编译补丁 |
| `scripts/install_hoi4.sh` | HOI4 一键安装配置 |
| `scripts/hoi4.sh`、`scripts/hoi4.desktop` | 游戏启动器与桌面图标 |
| `scripts/hoi4_icon_service.py` | 最小 FileManager1 D-Bus 服务 |
| `prebuilt_debs/` | 打补丁的 KWin + Xwayland 预编译包 |
| `prebuilt_box64/box64_v0.4.5_dynarec` | box64 v0.4.5（Dynarec）预编译二进制 |
| `scripts/build_box64.sh` | 从源码编译 box64 v0.4.5（含三个坑的规避） |
| `kwin-overlay/anland/` | AnlandBackend 源码 |
| `config/` | HOI4 配置样本（settings.txt / pdx_settings.txt / configs.user.ini） |
| `docs/` | 详细文档（完整部署文档.md / README.md / README_HOI4.md） |
