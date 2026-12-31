# 中文字形

汉化不附带字库。插件通过 Unity 的 Font.CreateDynamicFontFromOSFont 请求现有的 Microsoft YaHei、Microsoft YaHei UI、微软雅黑、SimHei 或 SimSun，并检查“舰、载、鹞”。本机实际选中了 Microsoft YaHei。找不到可用字库时跳过汉化。未安装、复制或修改 Windows 字体。

用 `tools/CheckFonts.ps1` 可以只读重查游戏内嵌字库和本机微软雅黑的字符覆盖。新增译文后还需查看实际字号、折行及遮挡。
