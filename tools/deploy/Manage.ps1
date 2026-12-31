#requires -Version 5.1
[CmdletBinding()]
param(
    [Parameter(Mandatory=$true)][ValidateSet('Install','Disable','Enable','Uninstall','Verify')][string]$Action,
    [string]$GameDir,
    [string]$Report
)
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
$manifest = 'CarrierDeckZH.manifest.json'
$loader = 'winhttp.dll'
$disabled = 'winhttp.dll.CarrierDeckZH.disabled'
$plugin = 'BepInEx\plugins\CarrierDeckZH\CarrierDeckZH.dll'
$payload = Join-Path $PSScriptRoot 'payload'
$runtime = @('BepInEx\LogOutput.log','BepInEx\config\BepInEx.cfg','BepInEx\cache\chainloader_typeloader.dat',
             'BepInEx\cache\harmony_interop_cache.dat')
$preserved = $null

function Find-CarrierDeck {
    $roots = @(
        foreach ($key in 'HKCU:\Software\Valve\Steam','HKLM:\SOFTWARE\WOW6432Node\Valve\Steam','HKLM:\SOFTWARE\Valve\Steam') {
            foreach ($name in 'InstallPath','SteamPath') {
                (Get-ItemProperty -LiteralPath $key -Name $name -ErrorAction SilentlyContinue | Select-Object -ExpandProperty $name -ErrorAction SilentlyContinue)
            }
        }
        Get-Process -Name Steam -ErrorAction SilentlyContinue | ForEach-Object {
            if ($_.Path) { [IO.Path]::GetDirectoryName($_.Path) }
        }
    ) | Sort-Object -Unique
    $libraries = @(
        foreach ($root in $roots) {
            $root
            $vdf = Join-Path $root 'steamapps\libraryfolders.vdf'
            if ([IO.File]::Exists($vdf)) {
                foreach ($line in [IO.File]::ReadLines($vdf)) {
                    if ($line -match '^\s*"path"\s+"([^"]+)"') { $Matches[1].Replace('\\','\') }
                }
            }
        }
    )
    $results = @(
        foreach ($lib in $libraries) {
            $acf = Join-Path $lib 'steamapps\appmanifest_580720.acf'
            if (![IO.File]::Exists($acf)) { continue }
            $info = [IO.File]::ReadAllText($acf)
            if ($info -match '"appid"\s+"580720"' -and $info -match '"installdir"\s+"([^\\/:"]+)"') {
                $dir = Join-Path $lib ('steamapps\common\' + $Matches[1])
                if ([IO.File]::Exists((Join-Path $dir 'CD.exe'))) { [IO.Path]::GetFullPath($dir) }
            }
        }
    ) | Sort-Object -Unique
    if (@($results).Count -ne 1 -or !$results) { throw '无法唯一定位游戏，请用 -GameDir 指定 Carrier Deck 安装目录。' }
    return $results
}

function Assert-PlainPath([string]$Path) {
    for ($p = $Path; $p; $p = [IO.Path]::GetDirectoryName($p)) {
        if (([IO.Directory]::Exists($p) -or [IO.File]::Exists($p)) -and
            ([IO.File]::GetAttributes($p) -band [IO.FileAttributes]::ReparsePoint)) {
            throw "为避免越界读写，不处理重解析点 $p"
        }
    }
}

function Get-LocalFiles([string]$Root, [string]$Dir = $Root) {
    foreach ($entry in (Get-ChildItem -LiteralPath $Dir -Force)) {
        if ($entry.Attributes -band [IO.FileAttributes]::ReparsePoint) { throw "跳过链接并停止操作 $($entry.FullName)" }
        if ($entry.PSIsContainer) { Get-LocalFiles $Root $entry.FullName }
        else { $entry.FullName.Substring($Root.Length + 1) }
    }
}

function Get-Digest([string]$File) {
    (Get-FileHash -LiteralPath $File -Algorithm SHA256 -ErrorAction Stop).Hash
}

function Write-NewJson([string]$File, $Object) {
    $value = ConvertTo-Json -InputObject $Object -Depth 7
    $out = [IO.File]::Open($File,'CreateNew','Write','None')
    try {
        $bytes = [Text.Encoding]::UTF8.GetBytes($value)
        $out.Write($bytes,0,$bytes.Length)
    } finally { $out.Dispose() }
}

function Assert-GameClosed {
    if (Get-Process -Name CD -ErrorAction SilentlyContinue) { throw '检测到 CD.exe，请正常退出游戏后重试。' }
}

function Read-Original {
    $base = @{}
    foreach ($row in (Import-Csv -LiteralPath (Join-Path $PSScriptRoot 'original.csv') -Encoding UTF8)) {
        if ($row.Path -notmatch '^(CD\.exe|steam_api\.dll|UnityPlayer\.dll|CD_Data\\[^:\/]+)$' -or
            $row.Path -match '(^|\\)\.{1,2}(\\|$)' -or $row.SHA256 -notmatch '^[a-f0-9]{64}$') {
            throw "原始文件清单无效 $($row.Path)"
        }
        $base.Add($row.Path,$row)
    }
    if ($base.Count -ne 142 -or !$base['CD.exe'] -or !$base['CD_Data\Managed\Assembly-CSharp.dll'] -or
        !$base['steam_api.dll'] -or !$base['UnityPlayer.dll']) { throw '需要 Build 17101646 完整基线 142 项。' }
    return $base
}

function Read-Payload {
    Assert-PlainPath $payload
    $items = @{}
    foreach ($rel in (Get-LocalFiles $payload)) {
        if ($rel -notmatch '^(winhttp\.dll|doorstop_config\.ini|\.doorstop_version|BepInEx\\(core\\[^\\]+|config\\BepInEx\.cfg|plugins\\CarrierDeckZH\\.+))$') {
            throw "不允许安装 $rel"
        }
        $file = Join-Path $payload $rel
        $items.Add($rel,[pscustomobject]@{Path=$rel; Length=([IO.FileInfo]$file).Length; SHA256=Get-Digest $file})
    }
    foreach ($required in $loader,'doorstop_config.ini','BepInEx\core\BepInEx.dll','BepInEx\core\BepInEx.Preloader.dll',$plugin) {
        if (!$items[$required]) { throw "补丁缺少 $required" }
    }
    return $items
}

# 安装记录只能指向当前补丁清单已有的路径，实际操作始终取包内路径。
function Read-Installed {
    $path = Join-Path $game $manifest
    if (![IO.File]::Exists($path)) { return @{} }
    $record = [IO.File]::ReadAllText($path) | ConvertFrom-Json
    if ($record.Name -ne 'CarrierDeckZH-580720-v1' -or $record.Files.Count -ne $bundle.Count) {
        throw '安装记录与包不匹配，请使用原安装包。'
    }
    $installed = @{}
    foreach ($item in $record.Files) {
        if (!$bundle[$item.Path] -or $item.SHA256 -notmatch '^[0-9a-fA-F]{64}$') { throw '安装记录路径或哈希无效。' }
        $installed.Add($bundle[$item.Path].Path,$item.SHA256)
    }
    return $installed
}

function Test-ChangedLoader($Entry) {
    $Entry.Kind -eq 'Edited' -and ($Entry.Path -match '\.(dll|exe|disabled)$' -or $Entry.Path -eq 'doorstop_config.ini')
}

function Get-Inspection {
    $all = @(Get-LocalFiles $game | Sort-Object)
    $managed = Read-Installed
    $changed = @()
    $missing = @()
    $extra = @()
    $seen = @{}
    foreach ($rel in $all) {
        $seen.Add($rel,$true)
        $file = Join-Path $game $rel
        $size = ([IO.FileInfo]$file).Length
        $hash = Get-Digest $file
        if ($original[$rel]) {
            if ($original[$rel].SHA256 -ne $hash -or [long]$original[$rel].Length -ne $size) {
                $changed += [pscustomobject]@{Path=$rel; OriginalSHA256=$original[$rel].SHA256; SHA256=$hash; Length=$size}
            }
            continue
        }
        $kind = 'Other'
        $key = $rel
        if ($rel -eq $disabled) { $key = $loader }
        if ($managed[$key]) {
            $kind = if ($managed[$key] -eq $hash) { 'Installed' } else { 'Edited' }
        } elseif ($managed.Count -gt 0) {
            if ($rel -eq $manifest) { $kind = 'Manifest' }
            elseif ($rel -in $runtime) { $kind = 'Runtime' }
        }
        $extra += [pscustomobject]@{Path=$rel; Kind=$kind; Length=$size; SHA256=$hash}
    }
    foreach ($rel in $original.Keys) { if (!$seen[$rel]) { $missing += $rel } }
    $absent = @()
    foreach ($rel in $managed.Keys) {
        if (!$seen[$rel] -and !($rel -eq $loader -and $seen[$disabled])) { $absent += $rel }
    }
    $state = 'NotInstalled'
    if ($managed.Count) {
        $state = if ($seen[$loader] -and !$seen[$disabled]) { 'Enabled' }
                 elseif ($seen[$disabled] -and !$seen[$loader]) { 'Disabled' }
                 else { 'Conflict' }
    }
    [pscustomobject]@{
        Timestamp=(Get-Date -Format o); AppId=580720; BaselineBuild=17101646; GameDir=$game; Action=$Action
        State=$state; OriginalCount=$original.Count; UnchangedCount=($original.Count - $missing.Count - $changed.Count)
        Changed=$changed; Missing=$missing; MissingPayload=$absent; Extra=$extra; Preserved=$preserved
    }
}

function Assert-Original($Status) {
    if ($Status.OriginalCount -ne $Status.UnchangedCount) { throw '原版文件与基线不符，安装或启用已中止。请先运行完整性检查。' }
    $acf = Join-Path ([IO.Path]::GetDirectoryName([IO.Path]::GetDirectoryName($game))) 'appmanifest_580720.acf'
    if ([IO.File]::Exists($acf) -and [IO.File]::ReadAllText($acf) -notmatch '"buildid"\s+"17101646"') {
        throw 'Steam 版本已变动，此补丁仅适配 Build 17101646。'
    }
}

function Remove-EmptyDirs([string[]]$Dirs) {
    foreach ($rel in ($Dirs | Sort-Object -Unique | Sort-Object Length -Descending)) {
        $dir = Join-Path $game $rel
        Assert-PlainPath $dir
        if ([IO.Directory]::Exists($dir) -and [IO.Directory]::GetFileSystemEntries($dir).Length -eq 0) {
            [IO.Directory]::Delete($dir,$false)
        }
    }
}

function Install-Translation($Status) {
    Assert-Original $Status
    if ($Status.State -ne 'NotInstalled') { throw '已安装，请先禁用、启用或卸载。' }
    foreach ($rel in 'BepInEx','MelonLoader','doorstop_libs','Mods','Plugins',$manifest,$disabled,$loader,'.doorstop_version','doorstop_config.ini') {
        if (Test-Path -LiteralPath (Join-Path $game $rel)) { throw "发现已有组件或同名路径，不会覆盖 $rel" }
    }
    foreach ($entry in $Status.Extra) {
        if ($entry.Path -match '\.(dll|asi|exe)$') { throw "发现其他可执行组件，请先核查 $($entry.Path)" }
    }
    $copied = @{}
    $statePath = Join-Path $game $manifest
    try {
        Assert-GameClosed
        $record = [pscustomobject]@{
            Name='CarrierDeckZH-580720-v1'; InstalledAt=(Get-Date -Format o)
            Files=@($bundle.Values | Sort-Object Path); Runtime=$runtime
        }
        Write-NewJson $statePath $record
        $copied.Add($manifest,(Get-Digest $statePath))
        # 最后才放置加载器。中途失败时只清理已成功创建且内容仍一致的文件。
        foreach ($rel in (@($bundle.Keys | Where-Object { $_ -ne $loader }) + @($loader))) {
            $dest = Join-Path $game $rel
            Assert-PlainPath $dest
            Assert-GameClosed
            [void][IO.Directory]::CreateDirectory([IO.Path]::GetDirectoryName($dest))
            [IO.File]::Copy((Join-Path $payload $rel),$dest,$false)
            $copied.Add($rel,$bundle[$rel].SHA256)
            if ((Get-Digest $dest) -ne $copied[$rel]) { throw "写入校验失败 $rel" }
        }
    } catch {
        if (!(Get-Process -Name CD -ErrorAction SilentlyContinue)) {
            foreach ($rel in (@($loader) + @($copied.Keys | Where-Object { $_ -notin $loader,$manifest }) + @($manifest))) {
                $file = Join-Path $game $rel
                Assert-PlainPath $file
                if ($copied[$rel] -and [IO.File]::Exists($file) -and (Get-Digest $file) -eq $copied[$rel]) {
                    [IO.File]::Delete($file)
                }
            }
            Remove-EmptyDirs $managedDirs
        }
        throw
    }
}

function Switch-Loader([string]$From, [string]$To) {
    $src = Join-Path $game $From
    $dst = Join-Path $game $To
    Assert-PlainPath $src
    Assert-GameClosed
    if ((Get-Digest $src) -ne (Read-Installed)[$loader]) { throw '加载器内容已变动，停止操作。' }
    [IO.File]::Move($src,$dst)
}

function Uninstall-Translation($Status) {
    $files = @($Status.Extra | Where-Object { $_.Kind -in 'Installed','Edited','Runtime','Manifest' })
    $keep = @($files | Where-Object { $_.Kind -in 'Edited','Runtime' })
    if ($keep.Count -gt 0) {
        $script:preserved = Join-Path $PSScriptRoot ('Preserved\' + (Get-Date -Format 'yyyyMMdd-HHmmss') + '-' + [guid]::NewGuid().ToString('N').Substring(0,8))
        foreach ($entry in $keep) {
            $backup = Join-Path $preserved $entry.Path
            Assert-PlainPath $backup
            [void][IO.Directory]::CreateDirectory([IO.Path]::GetDirectoryName($backup))
            [IO.File]::Copy((Join-Path $game $entry.Path),$backup,$false)
            if ((Get-Digest $backup) -ne $entry.SHA256) { throw "留存校验失败 $backup" }
        }
        Write-Host "已留存编辑过的文件及运行产物 $preserved"
    }
    Assert-GameClosed
    # 先移除加载器，最后移除记录。失败时可用同一安装包继续卸载。
    $ordered = @($files | Where-Object { $_.Path -in $loader,$disabled }) +
               @($files | Where-Object { $_.Path -notin $loader,$disabled,$manifest }) +
               @($files | Where-Object { $_.Path -eq $manifest })
    foreach ($entry in $ordered) {
        $path = Join-Path $game $entry.Path
        Assert-PlainPath $path
        if ((Get-Digest $path) -ne $entry.SHA256) { throw "文件已变动，停止清理 $path" }
        Assert-GameClosed
        [IO.File]::Delete($path)
    }
    Remove-EmptyDirs $managedDirs
}

$rc = 1
$lock = [Threading.Mutex]::new($false,'Local\CarrierDeckZH.580720.Management')
$held = $false
try {
    try { $held = $lock.WaitOne(0) } catch [Threading.AbandonedMutexException] { $held = $true }
    if (!$held) { throw '另一个管理操作正在运行。' }
    if ($Action -ne 'Verify') { Assert-GameClosed }
    if (!$GameDir) { $GameDir = Find-CarrierDeck }
    $game = (Get-Item -LiteralPath $GameDir).FullName.TrimEnd('\')
    if ($game -notmatch '^[A-Z]:\\.' -or ![IO.Directory]::Exists($game)) { throw '需指定本机游戏文件夹。' }
    Assert-PlainPath $game
    if ($Action -ne 'Verify' -and (![IO.File]::Exists((Join-Path $game 'CD.exe')) -or
        ![IO.Directory]::Exists((Join-Path $game 'CD_Data')))) { throw '目标目录缺少 CD.exe 或 CD_Data。' }
    if (($PSScriptRoot+'\').StartsWith($game+'\',[StringComparison]::OrdinalIgnoreCase)) { throw '请在游戏目录外解压并运行补丁。' }
    if ($Report) {
        $Report = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($Report)
        Assert-PlainPath $Report
        if (!$Report.EndsWith('.json',[StringComparison]::OrdinalIgnoreCase) -or $Report -notmatch '^[A-Z]:\\[^:]+$' -or
            $Report.StartsWith($game+'\',[StringComparison]::OrdinalIgnoreCase) -or (Test-Path -LiteralPath $Report) -or
            ![IO.Directory]::Exists([IO.Path]::GetDirectoryName($Report))) { throw '报告必须是游戏目录外的新 .json 文件，父目录须已存在。' }
    }
    Write-Host "检查游戏 $game"
    $original = Read-Original
    $bundle = Read-Payload
    $managedDirs = @('BepInEx\cache','BepInEx\patchers','BepInEx\config')
    foreach ($rel in $bundle.Keys) {
        for ($dir = [IO.Path]::GetDirectoryName($rel); $dir; $dir = [IO.Path]::GetDirectoryName($dir)) {
            $managedDirs += $dir
        }
    }
    $before = Get-Inspection
    if ($Action -notin 'Install','Verify') {
        if ($before.State -eq 'NotInstalled') { throw '未找到本补丁的安装记录，不进行操作。' }
        foreach ($entry in $before.Extra) {
            if ($entry.Kind -eq 'Other' -and $entry.Path -match '^BepInEx\\.*\.(dll|exe|asi)$') {
                throw "发现其他插件，避免影响共用加载器，已停止操作 $($entry.Path)"
            }
            if ((Test-ChangedLoader $entry) -and ($Action -eq 'Enable' -or $entry.Path -ne 'doorstop_config.ini')) {
                throw "已安装的加载组件被替换，停止操作 $($entry.Path)"
            }
        }
        if ($before.State -eq 'Conflict' -and
            ($Action -ne 'Uninstall' -or $loader -notin $before.MissingPayload)) { throw '加载器存在冲突或缺失，停止操作。' }
    }
    switch ($Action) {
        'Install' { Install-Translation $before }
        'Enable' {
            Assert-Original $before
            if ($before.MissingPayload.Count) { throw '补丁文件不完整，停止启用。' }
            if ($before.State -eq 'Disabled') { Switch-Loader $disabled $loader }
        }
        'Disable' { if ($before.State -eq 'Enabled') { Switch-Loader $loader $disabled } }
        'Uninstall' { Uninstall-Translation $before }
    }
    $after = if ($Action -eq 'Verify') { $before } else { Get-Inspection }
    if ($Report) { Write-NewJson $Report $after }
    Write-Host "补丁状态 $($after.State)    原文件 SHA-256 一致 $($after.UnchangedCount)/$($after.OriginalCount)    基线以外 $($after.Extra.Count)"
    foreach ($file in $after.Changed) { Write-Host "已变更 $($file.Path)" -ForegroundColor Red }
    foreach ($rel in $after.Missing) { Write-Host "缺失 $rel" -ForegroundColor Red }
    foreach ($rel in $after.MissingPayload) { Write-Host "缺少补丁文件 $rel" -ForegroundColor Yellow }
    foreach ($file in $after.Extra) { Write-Host "[$($file.Kind)] $($file.Path)" }
    $changedLoader = @($after.Extra | Where-Object { Test-ChangedLoader $_ })
    $rc = if ($after.UnchangedCount -ne $after.OriginalCount -or $after.State -eq 'Conflict' -or $after.MissingPayload.Count -or $changedLoader.Count) { 2 } else { 0 }
} catch {
    Write-Host "操作未完成。$($_.Exception.Message)" -ForegroundColor Red
    Write-Verbose $_.ScriptStackTrace
} finally {
    if ($held) { $lock.ReleaseMutex() }
    $lock.Dispose()
}
exit $rc

