# Apex 5 路由（Apex 5 router）

一个 PowerShell 7 小工具，给八爪鱼5（Apex 5）**按游戏二选一**：这一局走官方飞智空间站的自适应扳机，还是走社区版 ApexSenseBridge（ASB）+ 音频补位。

> 安装版自带的 `ApexSenseBridgePulse.exe` 已经会在后台自动做同样的选路（赛车走官方、其它 DualSense 游戏走社区+音频、其余直通），平时不需要手动跑本脚本。本目录保留给想手动控制、演练、排查或按游戏启动的高级用户。

它不碰手柄、不改服务、不改驱动、不改注册表、不写官方空间站目录。真正会写东西的只有三件：社区模式启动前备份并打开 `tray_settings.json` 的音频补位、启动 ASB Tray、启动游戏；其余全是只读预检。不带 `-DryRun` 才会真执行。

```
<仓库根>\tools\apex-router\
├─ Apex5.ps1                 入口：status / official / community / passthrough / stop / restore / play / menu
├─ config\routes.json        选路表：哪些进程走官方、哪些走社区、哪些直通
├─ scripts\                  ApexRouter.Common.ps1、Set-ApexMode.ps1、Stop-ApexLayers.ps1、Test-Preflight.ps1、Restore-*.ps1
└─ tests\                    Test-Router.ps1 与 fixtures（离线测试，不碰真进程）
```

## 为什么需要两个后端

同一时刻只能有一个程序写八爪鱼5 的扳机通道（厂商页 `0xFFA0`），官方空间站和 ASB 不能在同一局同时驱动。所以不是"都开着"，而是**开局前选一个**：

| 后端 | 什么时候用 | 代价 |
|---|---|---|
| 官方（official） | 赛车游戏，尤其《极限竞速：地平线 4/5/6》与 F1 23–25：有飞智专属遥测特调和 mod | 官方接管成虚拟 DualSense 时，宏、背键、配置切换会受限 |
| 社区（community） | 其它有 DualSense 原生适配、或 ASB 收录的游戏 | 扳机手感与官方接近但不完全相同；音频补位是合成震动，不是游戏事件 |
| 直通（passthrough） | 没有 DualSense 适配、也不在 ASB 列表里的游戏 | 不建虚拟手柄 |

`config\routes.json` 里每条规则写清进程名和理由；没匹配到的游戏走 `passthrough`。

## 怎么用

```powershell
# 只读看当前状态，不改任何东西
& 'C:\Program Files\PowerShell\7\pwsh.exe' -NoProfile -File .\Apex5.ps1 -Action status

# 一键：按进程名选路，社区模式会打开音频补位、启动 ASB Tray、再启动游戏
& 'C:\Program Files\PowerShell\7\pwsh.exe' -NoProfile -File .\Apex5.ps1 -Action play -GamePath '<游戏 exe 的完整路径>'

# 先演练，不真执行
& 'C:\Program Files\PowerShell\7\pwsh.exe' -NoProfile -File .\Apex5.ps1 -Action play -GamePath '<游戏 exe 的完整路径>' -DryRun

# 手动指定后端
& 'C:\Program Files\PowerShell\7\pwsh.exe' -NoProfile -File .\Apex5.ps1 -Action community
& 'C:\Program Files\PowerShell\7\pwsh.exe' -NoProfile -File .\Apex5.ps1 -Action official
& 'C:\Program Files\PowerShell\7\pwsh.exe' -NoProfile -File .\Apex5.ps1 -Action passthrough
```

`-Action stop` 只停它自己启动过的层；`-Action restore` 用恢复脚本把 HidHide、Tray 设置还原到开局前。

## 路径约定

脚本里的默认路径写在 `config\routes.json` 的 `paths` 段，换机器只改这里：

| 键 | 默认值 | 说明 |
|---|---|---|
| `asb_candidates` | `E:\ApexSenseBridge-Pulse` | 依次在这些目录里找 `ApexSenseBridgeTray.exe`、`ApexSenseBridge.exe` |
| `hidhide_cli` | `C:\Program Files\Nefarius Software Solutions\HidHide\x64\HidHideCLI.exe` | HidHide 官方安装位置 |
| `official_game_table` | `C:\Program Files\Flydigi Space Station\Configs\Controller\Trigger\adapterTriggerGames.json` | 官方适配表，只读 |
| `space_station_dir` | `C:\Program Files\Flydigi Space Station` | 官方安装目录，只读 |
| `fx_port` | `3241` | 旧 fx 链的端口，用来判断有没有残留进程 |

Tray 设置文件固定在 `%LOCALAPPDATA%\ApexSenseBridge\tray_settings.json`（ASB 自己定的位置），也可用 `-TraySettingsPath` 临时指到别处。

## 社区模式做了什么

1. 预检：ASB 是否已在跑、有没有虚拟 DualSense / 虚拟 Apex 6 残留、物理手柄在不在、官方服务状态、HidHide 状态、游戏是否在跑。
2. 备份 `tray_settings.json` 并写侧车 SHA-256，然后只改 `AudioAssist=true`，其余字段原样保留，原子替换并回读校验。
3. 启动 ASB Tray，等它把虚拟 DualSense 拉起。
4. 如果给了 `-GamePath`，启动游戏。
5. 游戏退出后 ASB 自己收工；需要还原时用 `scripts\Restore-ApexTraySettings.ps1`。

任何一步失败都会中止后面的步子，不会"设置改了但游戏没起来"或"Tray 没起但游戏起来了"。

## 还原

```powershell
# HidHide：还原到开局前（先 DryRun 看计划）
& 'C:\Program Files\PowerShell\7\pwsh.exe' -NoProfile -File .\scripts\Restore-HidHide.ps1 -DryRun

# Tray 设置：从备份文件还原，会先核对侧车 SHA-256
# 备份文件名形如 tray_settings.json.bak.<时间>.<sha10>，放在 %LOCALAPPDATA%\ApexSenseBridge\
& 'C:\Program Files\PowerShell\7\pwsh.exe' -NoProfile -File .\scripts\Restore-ApexTraySettings.ps1 -BackupPath '<备份文件路径>'

# 基线：恢复本项目记录的机器基线（HidHide、服务状态等）
& 'C:\Program Files\PowerShell\7\pwsh.exe' -NoProfile -File .\scripts\Restore-Baseline.ps1 -DryRun
```

Tray 正在跑时恢复脚本会拒绝执行，先手动退出 Tray。

## 预检看什么

`-Action status` 输出每一层一行，都是只读查询：

- `ASB`：Tray / engine / control / viiper 进程与角色。
- `VIRTUAL_DUALSENSE` / `VIRTUAL_APEX6`：有没有虚拟 054C:0CE6 或 37D7:2502。
- `PHYSICAL_APEX5`：物理 37D7:2501 是否可见、接口数。
- `SPACE_STATION_SERVICE` / `SPACE_STATION_UI`：官方服务状态与 UI 是否在跑。
- `HIDHIDE`：cloak 开关、隐藏项数、白名单数、物理手柄是否被藏。
- `FX`：旧 fx 进程、3241 端口、xHaptics 进程（残留就提示，不代杀）。
- `GAME`：目标游戏是否在跑。

## 退出码

| 码 | 含义 |
|---|---|
| 0 | 成功（含 DryRun 计划输出） |
| 1 | 预检发现阻塞（例如残留虚拟设备、Tray 已在跑、设置文件损坏） |
| 2 | 参数错误（例如 `-GamePath` 不存在） |
| 3 | 执行中途失败，已中止剩余步骤 |

## 测试

```powershell
& 'C:\Program Files\PowerShell\7\pwsh.exe' -NoProfile -File .\tests\Test-Router.ps1
```

测试全部离线：用 `tests\fixtures` 里的模拟状态文件，不启动 Tray、不启游戏、不改真实设置。

## 已知边界

- 本脚本是手动选路：按 `routes.json` 的进程名匹配，新游戏要自己加一条。安装版自带的 `ApexSenseBridgePulse.exe` 才做后台自动发现与自动选路。
- 官方路线只做预检和提示，不代你开官方空间站 UI。
- 官方接管时的宏/背键限制来自官方模式本身，脚本绕不过去。
- 只在 Windows 10 19045 + 八爪鱼5 上验证过；其它系统/手柄型号未验证。
