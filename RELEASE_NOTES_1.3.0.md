# ApexSenseBridge Pulse 1.3.0-pulse

这次为 Forza 系列加入 Data Out 遥测直连：不创建虚拟手柄，直接把游戏遥测写成八爪鱼 5 的扳机与握把反馈。

## 下载哪个

| 文件 | 用途 |
|---|---|
| `ApexSenseBridge-Pulse-Setup-1.3.0-pulse.exe` | **推荐**。一次装好程序、usbip-win2 0.9.8.0、HidHide 1.5.230、桌面快捷方式、开始菜单、开机后台待命、官方服务开机任务 |
| `ApexSenseBridge-Pulse-1.3.0-pulse-Portable.zip` | 免安装。解压后先以管理员运行 `Install-Drivers.cmd`，重启，再双击 `ApexSenseBridgePulse.exe` |
| `Apex5-Router.zip` | 高级手动选路：官方 / 社区 / 直通 / 按游戏启动，需要 PowerShell 7 |
| `SHA256SUMS.txt` | 上面文件的 SHA-256 |

## Forza 遥测直连

- Forza Horizon 4/5/6、Forza Motorsport、Forza Motorsport 7 默认走遥测直连。Tray 启动引擎命令 `forza-telemetry --port 5301 --redline-percent 92 --redline-release-percent 85 --grip on`，监听 `127.0.0.1` 的 UDP 5301，直接写八爪鱼 4/5 的扳机与握把；不创建虚拟 DualSense、不调用 HidHide、不经过飞智空间站。需要连接已验证、带自适应扳机的八爪鱼 4 或八爪鱼 5；APEX 6 不进入遥测路线，按普通路线规则处理。
- 游戏里打开 设置 > HUD 与游戏玩法，开启 Data Out，目标地址填 `127.0.0.1`，端口与 `Data/pulse_routes.json` 的 `telemetry_udp_port` 一致（默认 5301）。
- 走遥测直连时，请在飞智空间站里关闭（或不要启用）Forza 的官方自适应扳机模块，避免两边同时写扳机通道。启动时如果检测到 `SpaceStationService.exe` 或飞智空间站正在运行，会提示可能抢扳机通道，但不会结束它们。
- 需要保持「自动检测」「自动选路」「Forza 遥测直连」都开启，且游戏没有被你自己加入排除项。

### 扳机与握把

- 左扳机（刹车）：刹车值 > 25 且轮胎打滑超过阈值（默认 0.5）时，按打滑量给 35 Hz 颗粒震动，强度 60–160 递增。
- 右扳机（油门）按优先级从高到低：
  - 换挡：前进挡 1–10 之间换挡时给一次 50 ms 的咔嗒；换挡后转速仍高于红线时不会马上再提示红线，等转速回落到释放阈值以下再重新允许。
  - 红线：转速达到最高转速的 92% 时给 40 Hz 红线震动，回落到 85% 以下解除；只在前进挡 1–10 生效，到达 `telemetry_top_gear` 设定的挡位及以上不再提示（0 表示不抑制）。
  - 油门打滑：油门值 > 25 且驱动轮打滑超过阈值时，按打滑量给 30 Hz 震动，强度 60–160 递增。
  - 其余情况回到 Normal（无扳机效果）。
- 握把震动：按转速比输出基础强度（上限 140），再叠加驱动轮打滑量——前驱看前轮、后驱看后轮、四驱看四轮，左右分别取最大值；变化不足 2 时不重复写入。手柄校准里关闭震动时传 `--grip off`，握把不震动。
- 复位：比赛结束、超过 500 ms 没收到有效封包或退出时，左右扳机回到 Normal、握把震动归零。支持 311 / 331 / 324 字节的 Forza Dash 封包，无效封包会被忽略。

## 安装后怎么用

1. 双击安装包，按提示下一步；默认勾选桌面快捷方式、开机后台待命、官方服务开机任务。
2. 如果这次新装了驱动，重启 Windows。
3. 之后不用开窗口，直接启动 Forza 即可；第一次用之前先在游戏里把 Data Out 设成 `127.0.0.1` 和 5301，并在飞智空间站里关掉 Forza 的官方自适应扳机模块。
4. 要改开关时双击桌面 `ApexSenseBridge Pulse`，顶部切到 `设置`，左侧 Pulse 卡片里新增 `Forza 遥测直连（UDP 5301）` 开关和只读状态行：
   - `Forza 遥测直连已开启 · UDP 5301`
   - `Forza 遥测直连已暂停 · 请开启自动检测和自动选路（UDP 5301）`
   - `Forza 遥测直连已关闭 · 走官方路线`
   卡片下方写着游戏内 Data Out 的配置方法。
5. 关闭 `Forza 遥测直连`：Pulse 通过托管排除清单把 Forza 系列放回飞智空间站官方路线（不会改跑 `bridge-triggers`），需要先在空间站里为 Forza 启用并保存官方扳机配置；`F1_24.exe` 等 `forced_official_executables` 里的游戏始终走官方路线。重新打开后立即把遥测游戏的托管别名从排除清单移除，你自己加的排除项保留。
6. 规则在 `Data/pulse_routes.json`：`telemetry_enabled`、`telemetry_executables`、`telemetry_udp_port`、`telemetry_top_gear`、`telemetry_redline_percent`、`telemetry_redline_release_percent`。`force_community_executables` 优先级高于遥测，写进这里的游戏走社区路线且不会被自动排除。开关保存在 `%LOCALAPPDATA%\ApexSenseBridge\tray_settings.json` 的 `PulseTelemetryRouting`（缺失时默认开启），遥测参数与状态在 `%LOCALAPPDATA%\ApexSenseBridge\pulse_state.json` 的 `telemetry` 块。

## 这个版本改了什么

- 新增 Forza 遥测直连：`forza-telemetry` 引擎命令与八爪鱼 5 扳机/握把规则；Tray 新增 Forza 遥测开关、状态行和使用说明，九种语言文案补齐。
- `ForzaHorizon6.exe` 已从 `forced_official_executables` 移出，Forza Horizon 6 默认走遥测直连；`F1_24.exe` 仍走官方路线。
- 版本号统一为 `1.3.0` / `1.3.0-pulse`，覆盖引擎、Tray、Updater、Playnite 扩展和安装器。
- 合入上游 1.2.1（含 1.2.0）：虚拟 DualSense 扬声器/麦克风音频路由（默认关闭）、触摸板摇杆、Xbox Game Bar 小组件代码、会话内实时调参、APEX 4/5/6 系列修复与增强。
- 虚拟手柄后端升级到 VIIPER `v0.9.0-asb3`，不再包含 0.7.0。
- Tray 与学习测试项目升级到 .NET Framework 4.8.1，构建脚本不再依赖 4.6.2 目标包。

## 上游 1.2.1 / 1.2.0 合入内容

- **音频路由**：把游戏发给 DualSense 扬声器的声音输出到任意 Windows 播放设备，并可用指定录音设备驱动 DualSense 麦克风；在 Tray 设置页或命令行配置，默认关闭。它和 Pulse 的 Audio Assist 是两条独立管线，可以同时使用。
- **触摸板摇杆（APEX 6 Pro）**：按住选定按键移动摇杆即可操作 DualSense 触摸板，按下摇杆即点击；默认关闭。
- **Xbox Game Bar 小组件**：代码和构建/安装脚本已合入，但本次安装包和便携包不包含这个单独的 MSIX 小组件。
- **会话内实时调参**：游戏进行中可调整扳机/握把强度、握把静音、扳机效果和触摸板配置，无需重启桥接会话；Audio Assist 合成效果也会跟随强度和握把静音变化。
- **APEX 修复与增强**：APEX 6 Pro 支持 `0x99`、断电重连、陀螺仪方向与满扳机误判修复、加速度计刻度；APEX 5 陀螺仪轴；APEX 4 背键 `--rear-map`；APEX 4/5 虚拟 DualSense 声音速度与扬声器路由。
- **Tray 改进**：窗口可缩放/最大化、从通知区重启、隐藏“最近添加”货架、启动/恢复错误翻译、身份校验失败每局只提示一次。

## 隐私与更新

- 版本统计默认关闭；不再向上游中继发送版本统计或报告，报告功能改为打开 GitHub Issue 草稿。
- 检查更新指向 `Zey0829/ApexSenseBridge-Pulse`，支持 `ApexSenseBridge-Pulse-Setup-*.exe` 资产名并正确比较 `-pulse` 标签版本。
- 本分支安装包未签名：1.3.0 起的 Tray、Playnite 与 PowerShell 更新器会先确认资产来自本仓库 Release、资产名为 `ApexSenseBridge-Pulse-Setup-*.exe` 且产品名与版本匹配，再放行未签名安装包；1.2.1 及更早的旧版更新器仍会因签名校验拒绝自动安装并打开 Release 页面，需要手动下载一次新版安装包。
- 安装器保持 Pulse 独立产品身份和现有安装流程，新增 GPL 许可页；不默认开启匿名统计。

## 修复

- 修复 Tray 版本比较把 `1.3.0-pulse` 的第三段当成 0 的问题：带 `-pulse` 后缀的版本按数字部分比较，已有 1.2.1 用户可以正常看到 1.3.0 更新。
- 修复安装包校验拒绝 Pulse 产品名和版本后缀的问题：更新器同时接受 `ApexSenseBridge Pulse` 产品名与 `ApexSenseBridge-Pulse-Setup-*.exe` 资产名，版本比较忽略 `-pulse` 后缀。
- 修复 Audio Assist 合成效果与原生反馈交错时的抢占问题：空块不再误释放合成状态、合成覆盖后相同原生扳机效果能恢复原生输出、静默音频帧不再打断合成握把、`0x26` 按持续型原生扳机效果处理。

- 修复关闭再打开 `自动选路` 或 `Forza 遥测直连` 后，旧遥测别名残留在排除清单、或从 `auto_excluded` 被重新加回的问题：托管别名（标题、可执行文件名、Steam ID 等）只按当前开关状态加入或移除，你自己加的排除项保留。
- 修复 `自动检测` 或 `自动选路` 关闭时，遥测开关显示开启但路线实际不生效、排除项却不一致的问题：此时状态行显示已暂停；只有自动检测、自动选路和遥测开关都开启时才清理遥测的托管排除项，避免误删官方路线排除项。
- 修复需要手动修复的 Forza 游戏走遥测直连时被“需要手动修复”拦截的问题：打开遥测直连后直接启动 `forza-telemetry`；关掉遥测开关后恢复原来的手动修复流程。
- 修复遥测会话中断恢复或重试时丢失端口、红线阈值和 `top_gear` 的问题：恢复和重试沿用同一组遥测参数。
- 修复 `telemetry_executables` 写完整路径、带引号或大小写重复时匹配不到或重复的问题：启动器统一取文件名、去引号、大小写不敏感去重；`force_community_executables` 按游戏标题配置时也会让同一游戏的所有可执行文件退出遥测。
- 修复遥测参数异常：`telemetry_redline_release_percent` 高于 `telemetry_redline_percent` 时按后者处理，`telemetry_top_gear` 超出 0–12 时由启动器钳制到 0–12（状态文件里的无效值回退为 0），`pulse_state.json` 的 `telemetry` 块缺失或损坏时回退到原来的 `bridge-triggers` 参数。
- 修复不在游戏库里的 Forza 可执行文件在会话恢复阻塞期间不被跟踪的问题：未知遥测可执行文件也按进程生命周期跟踪。

## 已知限制

- Forza Data Out 不报告车辆最高挡位数；要避免最高挡断油时一直提示红线，请在 `Data/pulse_routes.json` 把 `telemetry_top_gear` 设成这辆车的最高挡（0–12）。
- 遥测直连只适用于 Forza 的 Data Out，且只支持 APEX 4/APEX 5；目标地址必须是 `127.0.0.1`，端口必须与 `telemetry_udp_port` 一致，且不要和飞智空间站的 Forza 官方扳机模块同时开。
- 走遥测直连时 Audio Assist 不参与；`系统声音补震动（Audio Assist）` 只作用于社区桥接路线。
- 换挡咔嗒和红线提示只对前进挡 1–10 生效。
- Xbox Game Bar 小组件是单独的 MSIX 包，本次安装包和便携包不包含；需要时按仓库 `scripts\build-widget.ps1` 自行构建。
- 上游音频路由默认关闭；开启前请按 Tray 设置页说明选择播放/录音设备。

## 许可与来源

本分支源码与程序按 GPL-3.0-or-later 发布；对应源码在这个仓库的 `v1.3.0-pulse` 标签。上游与第三方作者、借用内容和许可证见 README 的“致谢与借用的项目”和 `THIRD_PARTY_NOTICES.md`。本分支自行编译的程序和安装包未签名，SmartScreen 可能提示未知发布者；虚拟手柄后端 `libVIIPER.dll` 与 `viiper.exe` 取自上游发布的 `v0.9.0-asb3` 预编译包，带项目自签名测试证书。请用 `SHA256SUMS.txt` 核对下载。
