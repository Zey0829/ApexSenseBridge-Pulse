ApexSenseBridge Pulse 1.2.1-pulse
=================================

ApexSenseBridge Pulse 把两件事合在一个软件里：
- 官方飞智空间站：赛车游戏走官方自适应扳机（需要已安装飞智空间站）。
- 社区 ApexSenseBridge：其它有 DualSense 适配的游戏走社区虚拟手柄 + 音频补震动。

自动选路规则
------------
1. 赛车游戏且飞智空间站支持：官方路线（Pulse 不启动社区桥，空间站服务保持运行）。
2. 其它被 ApexSenseBridge 游戏库识别的游戏：社区路线（自动创建虚拟 DualSense，并打开音频补位）。
3. 其它游戏：直通（不创建虚拟手柄）。

安装版（推荐）
--------------
运行 ApexSenseBridge-Pulse-Setup-1.2.1-pulse.exe：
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
- 主界面「设置」页左侧 Pulse 卡片可以开关「系统声音补震动（Audio Assist）」和「自动选路」，并查看当前路线状态；关掉自动选路会保留你自己加的排除项。
- 设置文件：%LOCALAPPDATA%\ApexSenseBridge\tray_settings.json。Pulse 首次运行会备份原文件并写入 AudioAssist=true、自动检测和路线排除清单；之后保留你在界面里改过的选择。
- 自动排除规则：Data\pulse_routes.json。它只读飞智空间站官方游戏表和 Data\supported_games.json，不改官方文件。
- 日志：%LOCALAPPDATA%\ApexSenseBridge\logs\（pulse_launcher.log、tray_detection.log、tray_bridge.log）。
- 高级手动入口：ApexSenseBridgeTray.exe --show 打开主界面；tools\apex-router 提供命令行手动选路（需要 PowerShell 7）。

卸载
----
在 Windows 设置 > 应用 > 已安装的应用中卸载 ApexSenseBridge Pulse。卸载会正常退出 Tray、停止社区会话、恢复手柄可见性、删除快捷方式与官方服务计划任务；用户设置和共享驱动（usbip-win2、HidHide）会保留。需要彻底移除驱动时，在 Windows 设置里分别卸载 USBip 和 HidHide，再重启。

许可证与来源
------------
本分支源码与程序按 GPL-3.0-or-later 发布。上游与第三方作者、借用的内容和许可证见 Licenses\THIRD_PARTY_NOTICES.md 与仓库 README。
