#requires -Version 5.1
# 在临时目录创建占位文件。全程明确传入模拟目录，不运行任何游戏或加载器。
param([switch]$VerifyCacheOnly)
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
$root = [IO.Path]::GetFullPath((Join-Path $PSScriptRoot '..\..'))
$testId = 'fixture-' + [guid]::NewGuid().ToString('N')
$tmp = Join-Path $PSScriptRoot $testId
$game = Join-Path $tmp '游戏 目录'
$pkg = Join-Path $tmp '补丁 目录'
$manage = Join-Path $pkg 'Manage.ps1'
$dict = 'BepInEx\plugins\CarrierDeckZH\translations\menu.tsv'
$expected = @{}
$script:count = 0

function Write-SimulatedFile([string]$Path,[string]$Text) {
    if (!$Path.StartsWith($tmp+'\',[StringComparison]::OrdinalIgnoreCase)) { throw "越界 $Path" }
    [void][IO.Directory]::CreateDirectory([IO.Path]::GetDirectoryName($Path))
    [IO.File]::WriteAllText($Path,$Text)
}
function Confirm-Result([bool]$Result,[string]$Message) {
    if (!$Result) { throw $Message }
}
function Invoke-Manager([string]$Operation,[int]$Code=0,[string]$Destination='') {
    $script:count++
    $report = Join-Path $tmp ("result-$count.json")
    if ($Destination) { $report = $Destination }
    $messages = & $manage -Action $Operation -GameDir $game -Report $report -Verbose *>&1
    if ($LASTEXITCODE -ne $Code) { throw ("$Operation expected $Code, got $LASTEXITCODE" + [Environment]::NewLine + ($messages | Out-String)) }
    Write-Host "PASS $count $Operation ($Code)"
    if ($Code -ne 1) { [IO.File]::ReadAllText($report) | ConvertFrom-Json }
}
if (Test-Path -LiteralPath $tmp) { throw '临时目录已存在。' }
[void][IO.Directory]::CreateDirectory($pkg)
try {
    Copy-Item -LiteralPath (Join-Path $root 'tools\deploy\Manage.ps1') -Destination $manage
    $rows = Import-Csv -LiteralPath (Join-Path $root 'backup\original.csv') -Encoding UTF8
    foreach ($row in $rows) {
        if ($row.Path.Contains('..') -or $row.Path.Contains(':')) { throw '模板路径无效。' }
        $file = Join-Path $game $row.Path
        Write-SimulatedFile $file ('simulated ' + $row.Path)
        $row.SHA256 = (Get-FileHash -LiteralPath $file).Hash
        $row.Length = ([IO.FileInfo]$file).Length
        $expected[$row.Path] = $row.SHA256
    }
    $rows | Export-Csv -LiteralPath (Join-Path $pkg 'original.csv') -Encoding UTF8 -NoTypeInformation
    foreach ($item in 'winhttp.dll','doorstop_config.ini','BepInEx\core\BepInEx.dll','BepInEx\core\BepInEx.Preloader.dll',
            'BepInEx\plugins\CarrierDeckZH\CarrierDeckZH.dll',$dict) {
        Write-SimulatedFile (Join-Path $pkg "payload\$item") "placeholder $item"
    }
    if ($VerifyCacheOnly) {
        # 构造既有安装的模拟快照，旧版清单没有登记 Harmony 缓存。管理器只运行 Verify。
        $payload = Join-Path $pkg 'payload'
        $entries = @(
            foreach ($source in (Get-ChildItem -LiteralPath $payload -File -Recurse)) {
                $rel = $source.FullName.Substring($payload.Length + 1)
                Write-SimulatedFile (Join-Path $game $rel) ([IO.File]::ReadAllText($source.FullName))
                [pscustomobject]@{Path=$rel; Length=$source.Length; SHA256=(Get-FileHash -LiteralPath $source.FullName).Hash}
            }
        )
        $snapshot = [pscustomobject]@{Name='CarrierDeckZH-580720-v1'; Files=$entries; Runtime=@('BepInEx\cache\chainloader_typeloader.dat')}
        Write-SimulatedFile (Join-Path $game 'CarrierDeckZH.manifest.json') ($snapshot | ConvertTo-Json -Depth 5)
        $harmony = 'BepInEx\cache\harmony_interop_cache.dat'
        $unknown = 'BepInEx\cache\another.dat'
        Write-SimulatedFile (Join-Path $game $harmony) 'synthetic Harmony cache'
        Write-SimulatedFile (Join-Path $game $unknown) 'do not touch'
        $v = Invoke-Manager Verify
        $recognized = @($v.Extra | Where-Object { $_.Kind -eq 'Runtime' })
        $unmanaged = @($v.Extra | Where-Object { $_.Kind -eq 'Other' })
        Confirm-Result ($v.UnchangedCount -eq 142 -and $v.State -eq 'Enabled') '模拟快照识别失败'
        Confirm-Result ($recognized.Count -eq 1 -and $recognized[0].Path -eq $harmony) '缓存识别失败'
        Confirm-Result ($unmanaged.Count -eq 1 -and $unmanaged[0].Path -eq $unknown) '误认其他缓存'
        Write-Host 'PASS Harmony cache identified from earlier manifest, other cache left unmanaged.'
        return
    }
    $v = Invoke-Manager Verify
    Confirm-Result ($v.UnchangedCount -eq 142 -and $v.Extra.Count -eq 0) '基线不符'
    Invoke-Manager Install 1 (Join-Path $game 'forbidden.json')
    Invoke-Manager Install 1 (Join-Path $tmp 'result-1.json')
    $bad = Join-Path $game 'CD.exe'
    Write-SimulatedFile $bad 'different'
    $v = Invoke-Manager Verify 2
    Confirm-Result ($v.Changed.Count -eq 1 -and $v.Changed[0].Path -eq 'CD.exe') '变更检测失败'
    Invoke-Manager Install 1
    Write-SimulatedFile $bad 'simulated CD.exe'
    $disallowed = Join-Path $pkg 'payload\steam_api.dll'
    Write-SimulatedFile $disallowed 'forbidden'
    Invoke-Manager Install 1
    [IO.File]::Delete($disallowed)
    $loader = Join-Path $game 'winhttp.dll'
    Write-SimulatedFile $loader 'other loader'
    Invoke-Manager Install 1
    Confirm-Result ([IO.File]::ReadAllText($loader) -eq 'other loader') '覆盖了模拟共用组件'
    [IO.File]::Delete($loader)
    $bep = Join-Path $game 'BepInEx'
    [void][IO.Directory]::CreateDirectory($bep)
    Invoke-Manager Install 1
    [IO.Directory]::Delete($bep,$false)
    $v = Invoke-Manager Install
    Confirm-Result ($v.State -eq 'Enabled' -and $v.UnchangedCount -eq 142 -and $v.Extra.Count -eq 7) '安装检查失败'
    Invoke-Manager Install 1
    $v = Invoke-Manager Disable
    Confirm-Result ($v.State -eq 'Disabled' -and ![IO.File]::Exists($loader)) '加载器未禁用'
    $v = Invoke-Manager Enable
    Confirm-Result ($v.State -eq 'Enabled' -and [IO.File]::Exists($loader)) '加载器未启用'
    $pluginPath = Join-Path $game 'BepInEx\plugins\CarrierDeckZH\CarrierDeckZH.dll'
    $oldPlugin = [IO.File]::ReadAllText($pluginPath)
    Write-SimulatedFile $pluginPath 'unrelated data'
    $null = Invoke-Manager Verify 2
    Invoke-Manager Uninstall 1
    Confirm-Result ([IO.File]::ReadAllText($pluginPath) -eq 'unrelated data') '误删替换过的程序'
    Write-SimulatedFile $pluginPath $oldPlugin
    $null = Invoke-Manager Disable
    $configPath = Join-Path $game 'doorstop_config.ini'
    $oldConfig = [IO.File]::ReadAllText($configPath)
    Write-SimulatedFile $configPath 'changed config'
    Invoke-Manager Enable 1
    Write-SimulatedFile $configPath $oldConfig
    $null = Invoke-Manager Enable
    $v = Invoke-Manager Uninstall
    Confirm-Result ($v.UnchangedCount -eq 142 -and $v.Extra.Count -eq 0 -and ![IO.Directory]::Exists($bep)) '完整卸载失败'
    $null = Invoke-Manager Install
    $own = Join-Path $game 'CarrierDeckZH.manifest.json'
    $state = [IO.File]::ReadAllText($own)
    $fake = $state | ConvertFrom-Json
    $fake.Files[0].Path = '..\CD.exe'
    Write-SimulatedFile $own ($fake | ConvertTo-Json -Depth 6)
    Invoke-Manager Uninstall 1
    Write-SimulatedFile $own $state
    $foreign = Join-Path $game 'BepInEx\plugins\other.dll'
    Write-SimulatedFile $foreign 'unrelated'
    Invoke-Manager Disable 1
    Invoke-Manager Uninstall 1
    Confirm-Result ([IO.File]::ReadAllText($foreign) -eq 'unrelated') '干扰其他插件'
    [IO.File]::Delete($foreign)
    $foreignText = Join-Path $game 'BepInEx\plugins\other.txt'
    Write-SimulatedFile $foreignText 'do not delete'
    Write-SimulatedFile (Join-Path $game $dict) '自定义词典'
    Write-SimulatedFile (Join-Path $game 'BepInEx\LogOutput.log') 'runtime log'
    Write-SimulatedFile (Join-Path $game 'BepInEx\cache\chainloader_typeloader.dat') 'runtime cache'
    $null = Invoke-Manager Disable
    Write-SimulatedFile (Join-Path $game 'BepInEx\cache\harmony_interop_cache.dat') 'runtime harmony cache'
    $v = Invoke-Manager Uninstall
    Confirm-Result ($v.Extra.Count -eq 1 -and [IO.File]::ReadAllText($foreignText) -eq 'do not delete') '误删用户文件'
    Confirm-Result ([IO.File]::ReadAllText((Join-Path $v.Preserved $dict)) -eq '自定义词典') '词典未留存'
    Confirm-Result ([IO.File]::ReadAllText((Join-Path $v.Preserved 'BepInEx\LogOutput.log')) -eq 'runtime log') '日志未留存'
    Confirm-Result ([IO.File]::ReadAllText((Join-Path $v.Preserved 'BepInEx\cache\harmony_interop_cache.dat')) -eq 'runtime harmony cache') 'Harmony 互操作缓存未留存'
    foreach ($rel in $expected.Keys) {
        Confirm-Result ((Get-FileHash -LiteralPath (Join-Path $game $rel)).Hash -eq $expected[$rel]) "损坏模拟文件 $rel"
    }
    Write-Host "$count operations passed. 142/142 simulated originals unchanged."
} finally {
    $resolved = (Get-Item -LiteralPath $tmp).FullName
    if ($resolved -ne [IO.Path]::Combine($PSScriptRoot,$testId) -or $testId -notmatch '^fixture-[0-9a-f]{32}$') { throw '临时目录路径越界，停止清理。' }
    Remove-Item -LiteralPath $resolved -Recurse -Force
}

