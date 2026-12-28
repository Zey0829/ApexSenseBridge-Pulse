<div align="center">

<img src="assets/logo.png" width="112" alt="ApexSenseBridge">

# ApexSenseBridge Pulse

### ApexSenseBridge Pulse：八爪鱼5 的系统声音补震动，游戏不发震动时，按前台游戏的声音驱动握把震动与扳机，同时保留自适应扳机、宏、背键和配置切换。

[![version](https://img.shields.io/badge/version-1.3.0--pulse-111111)](CHANGELOG.md#130-pulse)
[![backend](https://img.shields.io/badge/backend-VIIPER%20%2B%20HidHide-2f81f7)](docs/audio-assist.md)
[![license](https://img.shields.io/badge/license-GPL--3.0--or--later-111111)](LICENSE)
[![platform](https://img.shields.io/badge/platform-Windows%2010%20%7C%2011%20x64-3c873a)](README.md#构建)

<sub>非官方 · ApexSenseBridge Pulse 分支 · 维护 <a href="https://github.com/Zey0829">Zey0829</a></sub>

</div>

---

> 非官方分支，与飞智（Flydigi）没有隶属或合作关系。
> 基于 [ReynArts/ApexSenseBridge](https://github.com/ReynArts/ApexSenseBridge) 1.2.1（已合入上游 1.2.0 与 1.2.1 的改动），本分支在它上面保留音频补位（Audio Assist）、一键安装、自动选路与 Forza 遥测直连；上游不合并本分支的改动。
> 本分支自行编译的引擎、Tray、启动器与安装程序未签名，以源码为准；虚拟手柄后端的 `libVIIPER.dll` 与 `viiper.exe` 取自上游发布的 `v0.9.0-asb3` 预编译包，带项目自签名测试证书。

把八爪鱼5 接到 PC 上时，很多游戏只认 Xbox 手柄，没有 DualSense 那套自适应扳机和精细震动；[ApexSenseBridge](https://github.com/ReynArts/ApexSenseBridge) 用一个虚拟 DualSense 把这些效果翻成八爪鱼5 能执行的形式，而且不像官方空间站的 DualSense 模式那样把宏、背键和配置切换接管掉。它缺的一件事是**系统声音**：游戏不发震动时，手柄就完全安静。本分支补上这一点——听前台游戏的输出声音，把低频转成握把震动、把持续音量和按压扳机合成扳机反馈；游戏自己发震动和扳机效果时，原生效果优先。

Audio Assist 在引擎里默认关闭；Pulse 首次配置会把它打开，之后可以在 Tray 的 `设置` → `Pulse` 卡片里随时开关。实现说明见 [docs/audio-assist.md](docs/audio-assist.md)。

## 上游 1.2.1 / 1.2.0 合并内容

本分支已合入上游 [ReynArts/ApexSenseBridge](https://github.com/ReynArts/ApexSenseBridge) 1.2.1（包含 1.2.0 的功能）。上游带来的主要改动：

- **音频路由（Audio routing）**：把游戏发给 DualSense 扬声器的声音输出到任意 Windows 播放设备，并可用指定录音设备驱动 DualSense 麦克风；默认关闭，设置页或命令行均可配置。
- **摇杆触摸板（Touchpad with a stick，APEX 6 Pro）**：按住 FN 等选定按键移动摇杆，就能在任意游戏里操作 DualSense 触摸板，按下摇杆即点击；默认关闭。
- **Xbox Game Bar 小组件（第一版）**：在 Game Bar 里查看桥状态，并用手柄调整扳机/握把强度、握把静音、扳机效果和触摸板配置；它是单独的 MSIX 包，不在安装器里。
- **会话内实时调参（Session tuning）**：游戏进行中从 Tray 滑块调整扳机/握把强度、握把静音和触摸板配置，无需重启桥；Game Bar 小组件走同一套实时通道。
- **APEX 修复与增强**：APEX 6 Pro 支持 `0x99` 版本并保持断电重连、修正固件 9.0.7.6+ 陀螺仪轴向与全型号加速度计刻度、修复单扳机振动误报满扳机与诊断扳机测试；APEX 5 修正陀螺仪轴向；APEX 4 支持 `--rear-map` 映射背键；APEX 4/5 修正虚拟 DualSense 声音速度与扬声器路由。
- **VIIPER 升级到 v0.9.0**：虚拟手柄后端延迟更低，新状态不再等下一个 1 ms tick。

上游 1.2.0/1.2.1 的完整列表见 [CHANGELOG.md](CHANGELOG.md) 的上游部分；本分支 1.3.0 的 Forza 遥测直连等改动见 [RELEASE_NOTES_1.3.0.md](RELEASE_NOTES_1.3.0.md)。

## 八爪鱼 5 上的一部分八爪鱼 6 Pro 特性

八爪鱼 6 Pro 独占的 2 kHz 原生握把触觉、线性马达 PCM 渲染和 12 个原生武器预设波形仍留在 6 Pro；Pulse 把另一部分体验带到了八爪鱼 5：

- **DualSense 扳机语义翻译**：与 6 Pro 同代，把分区力度、节奏效果、弓类末端释放等效果按原意变成八爪鱼 5 的扳机反馈。
- **系统声音补震动（Audio Assist）**：游戏不发震动时，用前台游戏的声音合成握把震动和扳机反馈，让八爪鱼 5 自己的握把电机也跟着游戏声音动起来。
- **板载配置 1–4、灯条同步、陀螺仪/加速度转发**：这些 6 Pro 上的能力在八爪鱼 5 上同样可用，配合一键安装与自动选路开箱即用。

Audio Assist 是本分支独有的补位，不是 6 Pro 的原生触觉；八爪鱼 5 的握把仍是自己的电机，不会变成线性马达。

## 它解决了什么

| 情况 | 上游 ApexSenseBridge 1.2.1 | 本分支 |
|---|---|---|
| 游戏发 DualSense 震动/扳机效果 | 翻译成八爪鱼5 的握把震动和扳机阻力 | 原样保留，原生效果优先 |
| 游戏完全不发震动（老游戏、只有声音） | 手柄安静 | 按前台游戏的低频声音补握把震动 |
| 扳机没有任何自适应效果的时候 | 只有物理扳机 | 按住 L2/R2 且声音够响时给振动式扳机反馈 |
| 桌面、启动器、浏览器在前台 | 不相关 | 明确忽略，不会把聊天提示音震到手柄上 |
| 宏、背键、配置切换 | 保留（虚拟 DualSense 不带官方那股接管） | 原样保留 |

## 怎么用（安装版，推荐）

1. 到 [Releases](https://github.com/Zey0829/ApexSenseBridge-Pulse/releases) 下载 `ApexSenseBridge-Pulse-Setup-1.3.0-pulse.exe`，双击，一路下一步。安装器会装程序、usbip-win2 0.9.8.0、HidHide 1.5.230 驱动、桌面快捷方式、开始菜单、开机后台待命，并按需把 `Flydigi Space Station Service` 设为开机启动（官方赛车路线用）。
2. 如果这次新装了驱动，重启 Windows。
3. 之后不用再打开任何窗口：开机后 Pulse 在后台待命，启动游戏即可。要调开关时双击桌面图标，顶部切到 `设置`，左侧 `Pulse` 卡片里有 `系统声音补震动（Audio Assist）`、`自动选路`、`Forza 遥测直连（UDP 5301）` 三个开关和当前路线状态：`系统声音补震动` 用前台游戏的声音补握把震动和扳机反馈，在下次启动桥接会话生效；`自动选路` 按下一节的规则自动注入或撤掉官方/直通排除项；`Forza 遥测直连` 决定 Forza 系列走直连遥测还是回飞智空间站官方路线。开关改完即保存，下次检测或启动游戏时按新选择处理。

## 自动选路规则

- **Forza 系列**（`Data/pulse_routes.json` 的 `telemetry_executables`：Forza Horizon 4/5/6、Forza Motorsport、Forza Motorsport 7）：默认走**遥测直连**。Tray 用 `forza-telemetry` 命令监听 `127.0.0.1` 的 UDP 5301（或 `telemetry_udp_port` 配置的端口），直接写八爪鱼 5 的扳机（刹车打滑、油门打滑、换挡咔嗒与红线提示）和握把转速震动；不创建虚拟 DualSense、不调用 HidHide、不经过飞智空间站。游戏里 Data Out 的目标地址要设成 `127.0.0.1`，端口与 `telemetry_udp_port` 一致。走遥测直连时请在飞智空间站里关闭（或不要启用）Forza 的官方自适应扳机模块，避免两边同时写扳机通道。红线提示的换挡挡位上限用 `telemetry_top_gear` 手动设置（0–12，默认 0 不抑制）：Data Out 不提供这辆车的最高挡位数，需要避免最高挡断油时一直提示红线，就把 `telemetry_top_gear` 填成这辆车的最高挡位，达到该挡位后不再提示红线换挡。
- **关闭 `Forza 遥测直连` 开关后**：这些 Forza 游戏回到官方路线（由 Pulse 放进排除清单，扳机交给飞智空间站；社区桥不会改跑 `bridge-triggers`）；`F1_24.exe` 等其它写进 `forced_official_executables` 的标题仍走官方路线，不受这个开关影响。
- **其它赛车游戏且飞智空间站支持**（官方游戏表里有、并且名字命中赛车关键词）：走官方路线。Pulse 把这些游戏放进 ASB 的排除清单，不会创建虚拟手柄，扳机交给飞智空间站。
- **其它被 ApexSenseBridge 游戏库识别的游戏**：走社区路线。Tray 自己发现游戏后创建虚拟 DualSense，并带 `--audio-assist` 开启声音补震动；游戏退出后桥自动停掉、手柄恢复可见。
- **其它游戏**（包括反作弊网游，见 `forced_passthrough_executables`）：直通，不创建虚拟手柄。
- **关闭 `自动选路` 后**：不再自动注入官方/直通排除项，立即撤掉上次托管项并回到 ApexSenseBridge 原有自动检测；你自己加的排除项保留。

双击桌面 `ApexSenseBridge Pulse` 打开的是 ASB 主界面；自动选路在后台一直生效，不依赖这个窗口。社区路线启动游戏时，如果飞智空间站窗口还开着，Tray 会先请求它正常关闭；它只是最小化到托盘而没退出时，请从托盘手动退出。飞智空间站的官方自适应扳机第一次需要在空间站里为游戏启用并保存一次，之后随服务自动生效。

规则写在 `Data/pulse_routes.json`，其中 `audio_assist`、`auto_detect_games`、`auto_route` 只是首次配置的默认值；遥测端口、阈值和 `telemetry_top_gear` 也在这里改。显式写进 `force_community_executables` 的游戏优先走社区路线：它会从 `telemetry_executables` 的遥测名单里移除，也不会进排除清单。Tray 的 `设置` → `Pulse` 卡片里改过的开关会保存到 `%LOCALAPPDATA%\ApexSenseBridge\tray_settings.json`，Pulse 启动器之后会保留你的选择，不再每次开机覆盖；你自己加的排除项和其它设置也都保留。日志在 `%LOCALAPPDATA%\ApexSenseBridge\logs\`。

## 手动方式（可选）

不想用自动选路时，Tray 的常规用法仍然可用；直接跑引擎并加参数：

```powershell
.\ApexSenseBridge.exe bridge-triggers --audio-assist
```

Forza 遥测直连也可以直接跑引擎（游戏内 Data Out 目标地址 `127.0.0.1`，端口要与 `--port` 一致，默认 5301）：

```powershell
.\ApexSenseBridge.exe forza-telemetry --port 5301 --redline-percent 92 --redline-release-percent 85 --grip on
```

`--top-gear 0..12` 对应 `telemetry_top_gear`，只在大于 0 时加进命令行。Tray 会把设置里的 `AudioAssist` 传给引擎；打开它就是打开音频补位，关掉就是 `--no-audio-assist`。强度用 `--audio-assist-gain 0..200`（默认 100）。关闭 `Forza 遥测直连` 开关不会改跑 `bridge-triggers`：Pulse 把 Forza 系列加入排除清单，让游戏回到飞智空间站的官方自适应扳机路线（先在空间站里为 Forza 启用并保存官方扳机配置）。

命令行按游戏二选一的脚本在 [tools/apex-router](tools/apex-router/README.md)：开局前在"官方自适应扳机"和"本分支社区模式"之间二选一，社区模式会先备份并打开音频补位。启动器参数：`--background` 后台待命，`--configure` 重算选路，`--shutdown` 正常退出 Tray 与桥，`--install-task` / `--remove-task` 管理官方服务开机任务。

## 构建

需要 Windows 10/11 x64、Visual Studio 2022/2026 生成工具（Desktop C++ 与 Windows SDK）、CMake 3.25+、MSBuild 与 .NET Framework 目标包；打安装包另需 Inno Setup 6。命令与上游一致：

```powershell
cmake -S . -B build-win -G 'Visual Studio 17 2022' -A x64
cmake --build build-win --config Release --parallel
```

```powershell
.\scripts\build-tray-app.ps1
```

一键启动器单独编译（只用 .NET Framework 自带的 csc，产物是 `build-win\Release\ApexSenseBridgePulse.exe`）：

```powershell
pwsh -NoProfile -File tools\pulse-launcher\build-launcher.ps1
```

Tray 与学习测试项目的目标框架是 .NET Framework 4.8.1，直接运行上面的构建脚本即可，不再需要命令行覆盖。

## 测试

```bash
ctest --test-dir build-win -C Release --output-on-failure
```

C++ 与契约测试全部离线，不连手柄、不连网络。Tray 的断言测试在 `tests\ApexSenseBridgeTray.LearningTests.csproj`。本次发布前跑过：C++ 测试全过，Tray 断言全过，版本契约脚本 `scripts\verify-version-consistency.ps1` 对 `1.3.0-pulse` 通过。用例数会随开发变化，以命令输出为准。

## 已知边界

- Audio Assist 只在一台 Windows 10 19045 机器、八爪鱼5、鸣潮和剑星上验过；其它游戏、八爪鱼4、长时间游玩未验证。
- 听的是声音，不是游戏事件：音乐和环境声也会被当成震动来源，所以有强度上限和静音衰减。
- 八爪鱼6 Pro 不走这条音频路径，它有自己的线性马达。
- 官方空间站和本桥不能在同一局同时写扳机通道，开局前要选一个；自动选路与 `tools/apex-router` 就是干这个的。Forza 遥测直连只支持 Forza 的 Data Out，目标地址 `127.0.0.1`，端口必须与 `telemetry_udp_port`（默认 5301）一致；走遥测直连时关闭飞智空间站里的 Forza 官方自适应扳机模块。关掉 `Forza 遥测直连` 开关会通过排除清单回到飞智空间站官方路线，这两种方式不要同开。
- 自动选路按进程名和官方游戏表判断；名字差异很大的自制版或重编译版游戏可能识别不到，写进 `Data/pulse_routes.json` 即可。
- 官方路线只负责“别让社区桥抢扳机”和“服务在跑”，飞智空间站里的游戏启用与扳机配置仍需首次手动设置并保存。
- 更新检查指向本分支 [Zey0829/ApexSenseBridge-Pulse](https://github.com/Zey0829/ApexSenseBridge-Pulse) 的 Releases；上游文档里的报告上传入口仍指向上游，用不到可以忽略。安装包未签名；1.3.0 起的更新器在确认资产来自本仓库 Release、产品名与版本匹配后放行 `ApexSenseBridge-Pulse-Setup-*.exe`，旧版更新器会拒绝自动安装并打开 Release 页面。
- 上游 README 写的 MIT 与 `LICENSE` 文件里的 GPL-3.0-or-later 不一致；本分支按 `LICENSE` 的 GPL-3.0-or-later 发布，完整许可见 [LICENSE-GPL-3.0.txt](LICENSE-GPL-3.0.txt)。

## 致谢与借用的项目

这个仓库不是从零写的。下面这些作者的项目直接构成了源码或运行时的一部分；完整版权声明和许可证原文在 [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md)。

| 项目 / 作者 | 借用了什么 | 许可 |
|---|---|---|
| [ReynArts/ApexSenseBridge](https://github.com/ReynArts/ApexSenseBridge)，作者 ReynArts | 整个 1.2.1 上游代码与架构（含 1.2.0 / 1.2.1 改动）；本分支在它上面加 Audio Assist、一键启动器、自动选路与 Forza 遥测直连 | GPL-3.0-or-later（按仓库 `LICENSE`；上游 README 的 MIT 字样与它冲突） |
| [OpenFlydigi](https://github.com/mkaliaha/openflydigi)，作者 Mikalai Kaliaha | 飞智身份请求/回复格式、APEX 5 DeviceType 白名单、相关协议行为，以及 `AdaptiveTriggerTranslation` 的扳机效果翻译 | MIT |
| [SteamlessController DualSense fork](https://github.com/david419kr/steamless-controller-XB-PS-NS)，作者 Dylan Deverill、david419kr | VIIPER 请求框架、补丁侧车兼容检查、DualSense 反馈帧压缩、Windows 侧车生命周期 | MIT |
| [Alia5/VIIPER](https://github.com/Alia5/VIIPER)，作者 Alia5 | 虚拟手柄侧：`libVIIPER.dll`、`viiper.exe`，本仓库带 `v0.9.0` 的改写补丁与源码说明 | GPL-3.0-or-later |
| [vadimgrn/usbip-win2](https://github.com/vadimgrn/usbip-win2)，作者 vadimgrn（OSSign 0.9.8.0 构建） | USB/IP 驱动，运行时依赖；源码仓库不打包驱动安装器 | BSD-2-Clause |
| [nefarius/HidHide](https://github.com/nefarius/HidHide)，作者 Eric Korff de Gidts、Benjamin Höglinger-Stelzer | 隐藏物理手柄用的 IOCTL 接口与配置语义 | MIT |
| [JosefNemec/Playnite](https://github.com/JosefNemec/Playnite)，作者 Josef Nemec | Playnite SDK 6.16，供 Playnite 插件编译期引用 | MIT |
| [Naerian/playnite-nx-audio-switcher](https://github.com/Naerian/playnite-nx-audio-switcher)，作者 Naerian | `IPolicyConfig` 声明与 Windows 默认音频端点切换写法 | MIT |
| [Chromium Core Audio](https://chromium.googlesource.com/chromium/src)，作者 The Chromium Authors | 从音频端点解析控制器 `PKEY_Device_InstanceId` 的拓扑路线 | BSD-3-Clause |
| [Wikimedia Commons Xbox 按键图标](https://commons.wikimedia.org/wiki/Category:Xbox_controller_buttons)，作者 Mliu92 | Tray 按键重映射面板里 View / Menu / 方向键 / LB / RB 的矢量路径（WPF 重绘） | CC BY-SA 4.0 |

本分支新增的 Audio Assist（`src/audio/` 与 CLI/Tray 的接入改动）由 Zey0829 编写，同样按 GPL-3.0-or-later 发布。音频补位是自行实现的 WASAPI 进程回环与 DSP，没有复制 `flydigi-xhaptics-bridge` 的代码；项目起因参考了该项目的音频思路。

## 许可

- 本仓库源码：GPL-3.0-or-later，完整许可见 [LICENSE-GPL-3.0.txt](LICENSE-GPL-3.0.txt)。
- 仓库里的虚拟手柄组件 `libVIIPER` / `viiper.exe` 同为 GPL-3.0-or-later，对应源码引用与 `v0.9.0` 补丁在 [third_party/viiper-patches](third_party/viiper-patches)。
- 图标与手柄图片沿用上游素材，来源见 [assets/controller-images.sources.md](assets/controller-images.sources.md)。
