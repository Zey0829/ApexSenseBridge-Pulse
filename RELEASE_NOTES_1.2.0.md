# ApexSenseBridge Pulse 1.2.0-pulse

八爪鱼 5 的官方 + 社区合流版。这次把“装、开、选路、收尾”做成一次安装后不用再管。

## 下载哪个

| 文件 | 用途 |
|---|---|
| `ApexSenseBridge-Pulse-Setup-1.2.0-pulse.exe` | **推荐**。一次装好程序、usbip-win2 0.9.8.0、HidHide 1.5.230、桌面快捷方式、开始菜单、开机后台待命、官方服务开机任务 |
| `ApexSenseBridge-Pulse-1.2.0-pulse-Portable.zip` | 免安装。解压后先以管理员运行 `Install-Drivers.cmd`，重启，再双击 `ApexSenseBridgePulse.exe` |
| `Apex5-Router.zip` | 高级手动选路：官方 / 社区 / 直通 / 按游戏启动，需要 PowerShell 7 |
| `SHA256SUMS.txt` | 上面文件的 SHA-256 |

## 第一次使用

1. 双击安装包，按提示下一步；默认勾选桌面快捷方式、开机后台待命、官方服务开机任务。
2. 如果这次新装了驱动，重启 Windows。
3. 之后不用开窗口，直接启动游戏。

桌面双击 `ApexSenseBridge Pulse` 会打开 ASB 主界面，作为安装版之外的手动兜底；平时后台仍然自动工作。

## 自动选路

- **赛车游戏 + 飞智空间站支持**：走官方路线。Pulse 在社区 Tray 启动前把这类游戏写进排除清单，不创建虚拟手柄，扳机交给官方服务。官方服务由安装时创建的开机任务拉起，`Flydigi Space Station Service` 保持运行。
- **其它 ApexSenseBridge 游戏库识别的游戏**：走社区路线。Tray 自己检测游戏，创建虚拟 DualSense，并带 `--audio-assist` 开启声音补震动；游戏退出后桥自动停止并恢复手柄可见性。
- **其它游戏**：直通，不创建虚拟手柄。在线反作弊游戏（如 Apex Legends）默认直通。

规则在 `Data/pulse_routes.json`，每次启动前由 `ApexSenseBridgePulse.exe --configure` 计算；只读飞智官方游戏表，不改官方文件。首次写入会备份 `%LOCALAPPDATA%\ApexSenseBridge\tray_settings.json`，并保留用户自己的设置与排除项。

社区游戏启动时，Tray 会先请求飞智空间站窗口正常关闭（不按 PID 杀进程）；如果它只最小化到托盘，请从托盘退出。官方自适应扳机首次仍需在飞智空间站里为游戏启用并保存一次，之后随服务自动生效。

## 这个版本改了什么

- 新增 Inno Setup 6 一键安装器：程序、驱动、快捷方式、开机后台、官方服务开机任务一次装好。
- 新增 `ApexSenseBridgePulse.exe`：自动写音频辅助与排除清单、后台待命、打开主界面、正常退出、管理官方服务任务。
- Tray 在社区会话启动前优雅关闭飞智空间站窗口；新增正常退出事件，启动器和卸载器不再需要强杀。
- 版本号统一为 `1.2.0` / `1.2.0-pulse`，覆盖引擎、Tray、Updater、Playnite 扩展和安装器。
- 保留 Audio Assist、虚拟 DualSense、宏、背键、配置切换；官方路线和社区路线不抢同一个扳机通道。

## 已验 / 未验

已验：C++ 测试、Tray 学习测试、启动器离线选路测试、版本契约、便携包解压后实际启动后台 Tray 并正常退出、Windows 10 19045 本机设置写入与备份。

未验：安装包在本机以管理员实际安装（需要 UAC 确认；安装器已编译并通过安装安全契约测试）；《鸣潮》《剑星》之外的 1.2.0 真机游戏；飞智空间站窗口关闭的实际行为（本机未开空间站 UI）；官方赛车路线（本机未装 Forza/F1）；八爪鱼 4 / 6 Pro；安装包签名与 SmartScreen。

## 许可与来源

本分支源码与程序按 GPL-3.0-or-later 发布；对应源码在这个仓库的 `v1.2.0-pulse` 标签。上游与第三方作者、借用内容和许可证见 README 的“致谢与借用的项目”和 `THIRD_PARTY_NOTICES.md`。程序未签名，SmartScreen 可能提示未知发布者；请用 `SHA256SUMS.txt` 核对下载。
