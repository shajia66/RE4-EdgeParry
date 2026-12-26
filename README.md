# 瞬刃 · RE4 Edge Parry

《生化危机 4 重制版》Windows 单机自动弹刀辅助，基于 [REFramework](https://github.com/praydog/REFramework)。当前版本 **1.2**。

脚本在游戏发出招架信号时尝试出刀。默认情况下，普通近战等待完美时机，投射物和里昂本篇巨型萨德勒的可格挡攻击也允许普通格挡。最终判定由游戏决定。

## 安装

1. 在游戏目录安装支持 Lua 的 REFramework。启动一次游戏，确认按 Insert 能打开菜单，然后退出游戏。
2. 选择下列一种安装方式。
   - **中文管理器**　下载 [EdgeParry.exe](dist/EdgeParry.exe)，打开后检查游戏目录。需要更换时选择游戏的 `re4.exe`，点击“启用自动弹刀”后即可关闭管理器。
   - **手动安装**　只下载根目录的 [EdgeParry.lua](EdgeParry.lua)，放到游戏目录下的 `reframework/autorun/` 文件夹。
3. 重新启动游戏。按 Insert，展开 **Script Generated UI → Edge Parry**，检查是否显示 Edge 1.2。

请装备可以使用的小刀。避免同时加载其他自动格挡模组。`v1/` 和 `package-1.1/` 是测试用旧版本，切勿将整个项目复制到自动加载目录。

## 操作

按 **F8** 暂停或恢复本次游戏的自动弹刀。下表中的选项默认开启，重新加载脚本会恢复默认值。

| 游戏内选项 | 作用 |
| --- | --- |
| Auto parry | 自动弹刀总开关 |
| Perfect timing only | 普通近战等待完美时机。取消后也尝试普通格挡 |
| Projectiles: allow regular timing | 飞斧、飞镰和弩箭等投射物允许普通格挡 |
| Saddler: knife prompt assist | 识别里昂本篇巨型萨德勒的小刀提示，补判连续突刺 |

本工具不自动闪避，不修改存档、血量或刀的耐久。不能让所有攻击都变得可格挡。萨德勒补判经过模拟事件测试，尚未完成实战验证。

## 查看记录与卸载

管理器显示最近一次运行的招架尝试、响应及信号数。同一攻击可能产生多次信号。响应按近期请求和游戏回调估算，可能包含手动操作，不能据此计算完美率。诊断信息保存在本机 `reframework/data/EdgeParry_status.json`，下一次加载时会覆盖。

退出游戏后，在管理器中点击“停用自动弹刀”，或将 `EdgeParry.lua` 移出自动加载目录。升级已识别的旧版时，管理器会在 `reframework/` 中保留备份。请勿删除其他模组依赖的框架文件。

## 构建和测试

在 Windows PowerShell 中运行以下命令。管理器使用 Windows .NET Framework 4.x 编译器，Node.js 仅用于运行模拟测试。

```powershell
.\Build.ps1 -test
npm ci --ignore-scripts
npm test
```

构建产物位于根目录的 `EdgeParry.exe`。测试涵盖安装、升级、停用、模拟招架和三个版本的事件对照。项目不包含游戏本体、REFramework 或游戏资源。

## 版本记录

- **1.2**　加入萨德勒小刀提示补判、连续突刺处理和独立统计。
- **1.1**　加入投射物识别和远程招架统计。
- **1.0**　自动弹刀、F8 开关和中文管理器。

非官方玩家项目，与 Capcom 无关联。开发参考 [REFramework Lua API](https://refdocs.praydog.com/api/sdk.html) 和 [RE4ModdingAPI](https://github.com/gben5692/RE4ModdingAPI)。
