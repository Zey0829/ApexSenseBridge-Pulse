# ApexSenseBridge Pulse 1.2.1-pulse

这次把 Pulse 自己的设置搬进了原版 Tray 界面：不用再改配置文件，开关就在「设置」页。

## 下载哪个

| 文件 | 用途 |
|---|---|
| `ApexSenseBridge-Pulse-Setup-1.2.1-pulse.exe` | **推荐**。一次装好程序、usbip-win2 0.9.8.0、HidHide 1.5.230、桌面快捷方式、开始菜单、开机后台待命、官方服务开机任务 |
| `ApexSenseBridge-Pulse-1.2.1-pulse-Portable.zip` | 免安装。解压后先以管理员运行 `Install-Drivers.cmd`，重启，再双击 `ApexSenseBridgePulse.exe` |
| `Apex5-Router.zip` | 高级手动选路：官方 / 社区 / 直通 / 按游戏启动，需要 PowerShell 7 |
| `SHA256SUMS.txt` | 上面文件的 SHA-256 |

## 这个版本改了什么

- Tray「设置」左侧新增 Pulse 卡片：`系统声音补震动（Audio Assist）`、`自动选路` 两个开关，以及只读的「当前路线状态」，显示自动排除了多少个游戏。
- 开关沿用原版设置行样式，九种语言文案都补齐了。
- 启动器把 `Data/pulse_routes.json` 里的 `audio_assist`、`auto_detect_games`、`auto_route` 当首次默认值；之后保留你在界面里改过的选择，不再每次开机覆盖。
- 关闭 `自动选路`：立即撤掉上次自动加入的排除项，保留你自己加的排除项，回到 ApexSenseBridge 原有自动检测；重新打开：立即恢复自动排除项，并在下次启动时按飞智官方表重算。
- `Audio Assist` 开关下次启动桥接会话生效。
- 版本号统一为 `1.2.1` / `1.2.1-pulse`，覆盖引擎、Tray、Updater、Playnite 扩展和安装器。

## 已验 / 未验

已验：引擎 Release 构建、Tray Release 构建、启动器构建；启动器离线测试 40 条断言通过；Tray 学习测试 1619 条断言通过；版本契约 `1.2.1-pulse` 通过；安装器编译通过；Tray 设置页实际打开确认能看到 Pulse 卡片、两个开关和路线状态。

未验：安装包在本机以管理员实际安装 1.2.1（安装器已编译并通过安装安全契约测试）；实际重启验证开机自启与官方服务任务；《鸣潮》《剑星》之外的 1.2.1 真机游戏；飞智空间站窗口关闭的实际行为；官方赛车路线；八爪鱼 4 / 6 Pro；安装包签名与 SmartScreen。

## 许可与来源

本分支源码与程序按 GPL-3.0-or-later 发布；对应源码在这个仓库的 `v1.2.1-pulse` 标签。上游与第三方作者、借用内容和许可证见 README 的“致谢与借用的项目”和 `THIRD_PARTY_NOTICES.md`。程序未签名，SmartScreen 可能提示未知发布者；请用 `SHA256SUMS.txt` 核对下载。
