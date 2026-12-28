ApexSenseBridge Pulse 1.3.0-pulse
=================================

ApexSenseBridge Pulse 把两件事合在一个软件里：
- 官方飞智空间站：赛车游戏走官方自适应扳机（需要已安装飞智空间站）。
- 社区 ApexSenseBridge：其它有 DualSense 适配的游戏走社区虚拟手柄 + 音频补震动。

自动选路规则
------------
1. Forza 系列（Forza Horizon 4/5/6、Forza Motorsport、Forza Motorsport 7）：默认遥测直连，直接驱动扳机与握把，不经过飞智空间站；游戏内 Data Out 目标地址填 127.0.0.1，端口用 5301（或在 Data\pulse_routes.json 的 telemetry_udp_port 配置）。走遥测直连时，请在飞智空间站里关闭（或不要启用）Forza 的官方自适应扳机模块，避免两边同时写扳机。在 Tray 里关掉「Forza 遥测直连」开关会通过排除清单把 Forza 放回飞智空间站官方路线（不会改跑 bridge-triggers），需先在空间站里为 Forza 启用并保存官方扳机配置。
2. 其它赛车游戏且飞智空间站支持（含 F1 系列）：官方路线（Pulse 不启动社区桥，空间站服务保持运行）。
3. 其它被 ApexSenseBridge 游戏库识别的游戏：社区路线（自动创建虚拟 DualSense，并打开音频补位）。
4. 其它游戏：直通（不创建虚拟手柄）。
5. 显式写进 force_community_executables 的游戏优先走社区路线：它会从 telemetry_executables 里移除，也不会进排除清单。

安装版（推荐）
--------------
运行 ApexSenseBridge-Pulse-Setup-1.3.0-pulse.exe：
- 一次装好程序、usbip-win2 / HidHide 驱动、桌面快捷方式、开始菜单、开机后台待命和官方服务随系统启动。
- 如果这次新装了驱动，安装结束请重启 Windows，再双击桌面 ApexSenseBridge Pulse。
- 重启后无需打开任何窗口：直接启动游戏，Pulse 会自动按上面的规则选路；游戏退出后社区桥自动停掉并恢复手柄可见性。

便携版（免安装）
----------------
1. 第一次使用：右键 Install-Drivers.cmd，以管理员身份运行；装完重启 Windows。
2. 双击 ApexSenseBridgePulse.exe（或在命令行运行它）即可启动；加 --background 可后台待命。
3. 便携版不会自动写开机启动；需要的话把 ApexSenseBridgePulse.exe --background 的快捷方式放到启动文件夹。
4. 便携版默认不创建“官方服务随系统启动”的计划任务；需要官方赛车路线时请先启动飞智空间站一次，或使用安装版。

使用说明
--------
- 双击桌面 ApexSenseBridge Pulse：首次会准备好设置并打开 ASB 主界面；之后每次双击都会打开主界面。
- 社区路线启动游戏时，如果飞智空间站窗口还开着，Pulse 会先请求它正常关闭；若它只是最小化到托盘而没有退出，请手动从托盘退出飞智空间站。
- 飞智空间站的官方自适应扳机首次需要在空间站里为对应游戏启用并保存一次；之后随服务自动生效。
- 主界面「设置」页左侧 Pulse 卡片可以开关「系统声音补震动（Audio Assist）」「自动选路」和「Forza 遥测直连（UDP 5301）」，并查看当前路线状态。系统声音补震动在下次启动桥接会话生效；自动选路决定是否自动写入/撤掉官方与直通排除项；关掉 Forza 遥测直连会让 Forza 回到官方路线（通过排除清单，不改跑 bridge-triggers）。三个开关改完即保存，下次检测或启动游戏时按新选择处理；关掉自动选路会保留你自己加的排除项。
- Forza 遥测直连的红线换挡提示档位上限在 Data\pulse_routes.json 的 telemetry_top_gear 手动设置（0..12，默认 0 不抑制）；Data Out 不提供这辆车的最高挡位数，需要避免最高挡断油时一直提示红线，就填这辆车的最高挡，达到该档位后不再提示红线换挡。
- 设置文件：%LOCALAPPDATA%\ApexSenseBridge\tray_settings.json。Pulse 首次运行会备份原文件并写入 AudioAssist=true、自动检测和路线排除清单；之后保留你在界面里改过的选择。路线状态在 %LOCALAPPDATA%\ApexSenseBridge\pulse_state.json。
- 自动排除规则：Data\pulse_routes.json（遥测端口 telemetry_udp_port、红线阈值、telemetry_top_gear 也在这里）。它只读飞智空间站官方游戏表和 Data\supported_games.json，不改官方文件。
- 日志：%LOCALAPPDATA%\ApexSenseBridge\logs\（pulse_launcher.log、tray_detection.log、tray_bridge.log）。
- 高级手动入口：ApexSenseBridgeTray.exe --show 打开主界面；tools\apex-router 提供命令行手动选路（需要 PowerShell 7）。

卸载
----
在 Windows 设置 > 应用 > 已安装的应用中卸载 ApexSenseBridge Pulse。卸载会正常退出 Tray、停止社区会话、恢复手柄可见性、删除快捷方式与官方服务计划任务；用户设置和共享驱动（usbip-win2、HidHide）会保留。需要彻底移除驱动时，在 Windows 设置里分别卸载 USBip 和 HidHide，再重启。

许可证与来源
------------
本分支源码与程序按 GPL-3.0-or-later 发布。上游与第三方作者、借用的内容和许可证见 Licenses\THIRD_PARTY_NOTICES.md 与仓库 README。
