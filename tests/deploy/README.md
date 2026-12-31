# 安装管理回归测试

在独立 PowerShell 中从工程根目录运行 `powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\tests\deploy\Test-Manage.ps1`。请在游戏关闭时运行，因为管理脚本会拒绝与 CD.exe 并行更改文件。

本次 Windows PowerShell 5.1 模拟测试共 24 次操作，预期通过和预期拒绝的结果均符合断言。临时游戏目录使用基线中的 142 个相对路径，文件内容为占位文本。补丁载荷也为占位文本。最终逐文件复核 142/142 个模拟原件一致。测试结束删除本轮新建的唯一临时目录。

覆盖安装、重复安装、禁用、启用、从两种状态卸载、SHA-256 变更、错误报告路径、Steam DLL 禁止写入、已有加载器、已有 BepInEx、被替换的插件、被修改的加载配置、篡改的安装记录、后来加入的其他插件和普通文件、编辑过的词典、运行日志与缓存留存。

此测试未运行游戏、加载 DLL、访问成就或验证真实游戏目录的安装效果。实机结果以项目根目录 TEST_REPORT.md 为准。

## Harmony 缓存补充测试

`powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\tests\deploy\Test-Manage.ps1 -VerifyCacheOnly` 构造旧版安装记录和模拟缓存，管理器仅执行 Verify。检查通过，`BepInEx\cache\harmony_interop_cache.dat` 归为 Runtime，同目录任意其他 .dat 仍为 Other。相关保护及留存行为可运行完整测试复查。
