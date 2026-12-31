# Carrier Deck 航母甲板简体中文补丁

适用于 Steam Windows x64，AppID 580720，游戏 1.1.4，Build 17101646。本补丁通过 BepInEx 5.4.23.6 和本地词典在 uGUI 绘制时显示中文，保留游戏逻辑读取的原文。使用 Windows 已有的中文字体，保持原始游戏资源完整。

## 安装

在 [Releases](../../releases) 下载 Windows 补丁 ZIP。退出游戏后解压至游戏目录外，双击 `1-安装汉化.cmd`，然后从 Steam 游戏库启动。包内另外提供禁用、启用、卸载和完整性检查工具。保留整包，卸载时需要与安装记录匹配。

运行词典在游戏目录的 `BepInEx\plugins\CarrierDeckZH\translations`。退出游戏后可使用 UTF-8 编辑器修改 TSV 的第二列。原文、制表符、参数、富文本标记和机型代号须保留。

## 构建

使用 Windows PowerShell 5.1 和本机正版游戏。将下面的示例目录改为你的游戏目录。

```powershell
$GameDir = 'X:\SteamLibrary\steamapps\common\Carrier Deck'
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\tools\Build.ps1 -Root $GameDir
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\tools\Extract.ps1 -Root $GameDir
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\tests\Check.ps1
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\tools\CheckFonts.ps1 -Root $GameDir
```

`build\trial` 含本地构建的安装包。`backup\original.csv` 是此 Steam 构建的原文件相对路径、尺寸及 SHA-256。`build\BepInEx.zip` 是经过校验的上游离线依赖。环境和测试信息参见 [验证范围](TEST_REPORT.md)。第三方署名与源码参见 [组件说明](notices/README.md)。

本项目为非官方补丁。使用补丁需要自备正版游戏。
