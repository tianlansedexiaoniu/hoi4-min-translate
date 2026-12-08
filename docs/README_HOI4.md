# HOI4 1.19.2 在 aarch64 / Kali / box64 上的一键安装与配置

> 适用环境：Android 15 内核 + Kali arm64 chroot + Anland5 桌面（KWin + Xwayland + XFCE）
> 游戏本体：x86-64 Linux ELF，由 **box64 v0.4.3** 的 Dynarec 转译执行（不是原生运行）
> 一键脚本：`/home/kali/install_hoi4.sh`（root 权限运行）

---

## 一、快速开始

```bash
# 全流程安装 + 配置（幂等，可重复运行）
bash /home/kali/install_hoi4.sh all

# 日常体检
bash /home/kali/install_hoi4.sh check

# 启动 / 停止游戏
bash /home/kali/install_hoi4.sh start
bash /home/kali/install_hoi4.sh stop
```

单项操作：`install`（恢复游戏本体）、`config`（写配置）、`launcher`（重建启动脚本+图标）、`service`（图标 D-Bus 服务）。

---

## 二、环境构成

| 项 | 值 |
|---|---|
| 宿主 | Android 15 内核，8 核 aarch64，10 GiB RAM + 11 GiB zram |
| 系统 | Kali GNU/Linux Rolling arm64 |
| 桌面 | Anland5：KWin(wayland) + Xwayland + XFCE 4 |
| 转译 | box64 **v0.4.3 系统包**（`/usr/bin/box64`） |
| 游戏 | HOI4 1.19.2 MULTi10，GNU/Linux native (jc141 repack, appid 394360) |
| DRM | 内置 Goldberg Steam Emulator |
| 游戏目录 | `/opt/hoi4`（11 GB，42 个 DLC） |
| 游戏源 | `/root/dl/pkg/opt/hoi4`（完整副本，用于恢复） |

**关键前提**：所谓「Linux native」只是不需要 Wine，二进制仍是 x86-64，必须靠 box64 转译。

---

## 三、安装流程（脚本 `install` 阶段做的）

1. **游戏本体**：检查 `/opt/hoi4/hoi4` 是否存在且完整；若缺失，从 `/root/dl/pkg/opt/hoi4` 恢复（11 GB）。
   - 若源也没有，尝试从 `/root/dl/hearts-of-iron-iv_1.19.2_amd64.deb` 用 `dpkg-deb -x` 解包。
   - **注意**：`/opt/hoi4` 有时会被清空，只剩 `path/relative/to/dll/394360/` 这种空目录（Goldberg 生成物），此时必须恢复。
2. **DLC**：42 个，位于 `/opt/hoi4/dlc/`。不要禁用全部 DLC —— 会导致装备图形数据库错误（`GER_super_heavy_armor_entity` 等缺失，error.log 暴涨到 250 KB）。

---

## 四、配置流程（脚本 `config` 阶段做的）

配置文件位置：`/home/kali/.local/share/Paradox Interactive/Hearts of Iron IV/`

| 文件 | 作用 | 关键设置 |
|---|---|---|
| `settings.txt` | 图形/UI | `size=2670x1200`、`fullScreen=yes`、`borderless=yes`、`gui_scale=1.3`、`shadows=no`、`multi_sampling=0` |
| `pdx_settings.txt` | 语言 | `l_simp_chinese` |
| `GSE Saves/settings/configs.user.ini` | Goldberg 语言 | `language=schinese` |

**坑**：游戏退出时会把当前显示模式**回写**到 `settings.txt`。如果用窗口模式启动过，退出后配置会被覆盖成 `fullScreen=no`。解决：保持全屏启动，或重新跑 `install_hoi4.sh config`。

**UI 缩放**：`gui_scale` 实测 1.2 / 1.3 都可，当前 1.3。

---

## 五、box64 参数：为什么用默认

经过多轮 A/B 实测：

| 参数组合 | 出窗口 | 结果 |
|---|---|---|
| **全默认（当前采用）** | ~4s | 最稳，RSS 最低（484 MB） |
| 默认 + `renice -20` | ~6s | 也能加载（renice 不是卡死元凶，之前判断有误） |
| 保守优化（DYNACACHE + BIGBLOCK=0 + MAXCPU=6 + SSE42） | ~10s | 也能加载，swap 最低，用户实测体感最快 |
| 激进调优（SAFEFLAGS=0 / STRONGMEM=0 / DIRTY=1 / AVX=2 等） | — | **卡死**在 `Done creating device`，日志停滞、内存暴涨 |

**结论**：
- 导致最初卡死的真正原因是**禁用全部 DLC 造成的内存压力** + 激进 box64 参数叠加。
- 当前启动脚本用**纯默认** box64 参数（`exec /usr/bin/box64 /opt/hoi4/hoi4 -dx11`），最稳。
- `DynaCache=1`（缓存落盘）在 `/home/kali/.cache/box64`（4.7 MB），保留可加速转译。
- **不要**用自编译的 v0.4.4（`-O3 -march=native -flto`），实测不如系统 v0.4.3 稳定。

---

## 六、启动器与图标（脚本 `launcher` 阶段做的）

三个入口：

1. **面板图标（推荐，实测可用）**：XFCE 面板 launcher 插件 `plugin-23`，配置文件
   `/home/kali/.config/xfce4/panel/launcher-23/17964641002.desktop`，`Exec=/home/kali/hoi4.sh`。
   已注册到 `xfce4-panel.xml` 的 `plugin-ids`，当前在面板中（位置可调整）。
2. **桌面图标**：`/home/kali/Desktop/hoi4.desktop`，最简格式，已标记 `metadata::trusted=true`。
3. **命令行**：`bash /home/kali/install_hoi4.sh start`。

**核心坑 —— 桌面图标双击报 `requires a file manager service`**：
- 原因：xfdesktop 双击 .desktop 时需要 `org.freedesktop.FileManager1` D-Bus 服务；该环境没有文件管理器常驻。
- 解决：`service` 阶段用 python 提供最小 FileManager1 服务（`/home/kali/hoi4_icon_service.py`，不依赖 thunar），并挂到 `start_xfce_anland5.sh` 开机自启。
- 另外：xfconf 改配置后必须**重启 xfconfd** 才会重载（`pkill -x xfconfd`），否则读的是内存缓存。
- 面板 launcher 走的是另一条路径，不受此 bug 影响，所以推荐用面板图标。

---

## 七、显示会话维护

桌面由 `/home/kali/start_xfce_anland5.sh` 启动（以 root 在 chroot 运行，Android 重启后需重跑）。

**不要用普通后台任务（`run_in_background`）启动 xfdesktop / xfce4-panel** —— 任务退出时会连带杀掉整个进程组，导致 Xwayland 和 kwin 一起崩（`:0` 消失）。

恢复桌面：
```bash
bash /home/kali/restart_anland5.sh    # 用 setsid 脱离会话，正确恢复
```

`restart_anland5.sh` 会重置面板 plugin-ids，所以恢复后需要重跑 `install_hoi4.sh launcher` 把 HOI4 图标重新置顶。

---

## 八、已知问题与边界

- **开局后 tick 慢**：42 DLC + 13414 省份 + 全屏纹理会把内存吃满（VmSwap 曾达 4.46 GB），zram 换页风暴导致时间流速慢。这是内存压力，不是 box64 参数问题；测试显示禁用全部 DLC 能降 swap，但会破坏装备图形，需权衡。
- **音频**：`ALSA write failed / Unknown PCM default` 属正常告警，游戏可运行。
- **Mesa**：`kgsl_pipe_get_param invalid param id: 14` 是 freedreno 驱动的告警，不影响启动。
- **不要做**：`swapoff`、`drop_caches`、`sysctl` 写入、修改 zram —— 之前有次设备重启疑似与此相关，本脚本一律不碰。

---

## 九、文件清单

| 路径 | 用途 |
|---|---|
| `/home/kali/install_hoi4.sh` | 一键安装配置脚本（本文主角） |
| `/home/kali/README_HOI4.md` | 本文档 |
| `/home/kali/hoi4.sh` | 游戏启动脚本（被图标调用） |
| `/home/kali/Desktop/hoi4.desktop` | 桌面图标 |
| `/home/kali/.config/xfce4/panel/launcher-23/17964641002.desktop` | 面板图标配置 |
| `/home/kali/hoi4_icon_service.py` | 最小 FileManager1 D-Bus 服务 |
| `/home/kali/start_hoi4_icon_service.sh` | 图标服务启停脚本 |
| `/root/dl/HOI4_box64_diagnosis.md` | 性能诊断报告（交给 AI 交叉验证用，与本文不同） |
| `/sdcard/AI垃圾桶/HOI4_box64_diagnosis.md` | 同上（sdcard 副本） |
