[CmdletBinding()]
param(
    [string] $SteamRoot,
    [string] $GameRoot,
    [string] $PlayerRoot = "$env:USERPROFILE\AppData\LocalLow\Every Single Soldier\Carrier Deck"
)
# No Steam or game API calls. Reads only app-specific log records and cached data.
$ErrorActionPreference = 'Stop'
if (!$SteamRoot) {
    $steamExe = (Get-Process -Name Steam -ErrorAction SilentlyContinue | Select-Object -First 1).Path
    if ($steamExe) { $SteamRoot = Split-Path -Parent $steamExe }
    else { $SteamRoot = (Get-ItemProperty -LiteralPath 'HKCU:\Software\Valve\Steam').SteamPath }
}
if (!$GameRoot) {
    $lines = Get-Content -LiteralPath "$SteamRoot\steamapps\libraryfolders.vdf" -Encoding UTF8
    foreach ($line in $lines) {
        if ($line -notmatch '^\s*"path"\s*"([^"]+)"') { continue }
        $apps = Join-Path ($Matches[1].Replace('\\','\')) 'steamapps'
        $manifest = Join-Path $apps 'appmanifest_580720.acf'
        if (!(Test-Path -LiteralPath $manifest)) { continue }
        $contents = Get-Content -Raw -LiteralPath $manifest -Encoding UTF8
        if ($contents -match '"installdir"\s*"([^"]+)"') {
            $GameRoot = Join-Path "$apps\common" $Matches[1]
            break
        }
    }
}
if (!$GameRoot -or !(Test-Path -LiteralPath "$GameRoot\CD.exe")) { throw 'App 580720 installation not found.' }
function Get-LogExcerpts([string]$name) {
    $source = Join-Path "$SteamRoot\logs" $name
    if (Test-Path -LiteralPath $source) {
        Select-String -LiteralPath $source -Pattern '\b580720\b' -Encoding UTF8 |
            Select-Object -Last 8 |
            ForEach-Object {
                $_.Line -replace '\[U:1:\d+\]', '[user]' -replace '(?i)user \d+', 'user [redacted]' -replace '\d{7,}', '[redacted]' -replace '(?i)\\Users\\[^\\]+\\', '\Users\[redacted]\'
            }
    }
}
$cache = @(
    foreach ($item in (Get-ChildItem "$SteamRoot\userdata\*\config\librarycache\580720.json" -File | Sort-Object LastWriteTime -Descending)) {
        $data = Get-Content -Raw -LiteralPath $item.FullName -Encoding UTF8 | ConvertFrom-Json
        $ach = $null
        foreach ($entry in $data) {
            if ($entry[0] -eq 'achievements') { $ach = $entry[1].data; break }
        }
        if ($null -eq $ach) { continue }
        $minutes = $null
        $configPath = Join-Path $item.Directory.Parent.FullName 'localconfig.vdf'
        if (Test-Path -LiteralPath $configPath) {
            $local = Get-Content -LiteralPath $configPath -Raw -Encoding UTF8
            if ($local -match '"580720"\s*\{([^{}]*)' -and $Matches[1] -match '"Playtime"\s*"(\d+)"') { $minutes = [int]$Matches[1] }
        }
        $unlocked = @($ach.vecHighlight) + @($ach.vecAchievedHidden)
        [pscustomobject]@{
            CacheModified = $item.LastWriteTime.ToString('s')
            Achieved = $ach.nAchieved
            Total = $ach.nTotal
            HighlightedUnlockedIDs = @($unlocked | Where-Object { $_.bAchieved } | Select-Object -ExpandProperty strID -Unique | Sort-Object)
            PlaytimeMinutes = $minutes
        }
    }
)
$originals = @(
    foreach ($rel in @('CD.exe','steam_api.dll','CD_Data\Plugins\steam_api64.dll','CD_Data\Plugins\CSteamworks.dll','CD_Data\Managed\Assembly-CSharp.dll','CD_Data\Managed\Assembly-CSharp-firstpass.dll','CD_Data\Managed\UnityEngine.UI.dll')) {
        $path = Join-Path $GameRoot $rel
        $digest = if (Test-Path -LiteralPath $path -PathType Leaf) { (Get-FileHash -LiteralPath $path -Algorithm SHA256).Hash } else { 'absent' }
        [pscustomobject]@{File = $rel; SHA256 = $digest}
    }
)
$stats = @(
    foreach ($item in Get-ChildItem "$SteamRoot\appcache\stats\UserGameStats*580720.bin" -File | Sort-Object Name) {
        if ($item.Name -notmatch '^UserGameStats(Schema|_[0-9]+)_580720\.bin$') { continue }
        [pscustomobject]@{Category = $(if ($item.Name -like '*Schema*') { 'schema' } else { 'user' }); SHA256=(Get-FileHash -LiteralPath $item.FullName -Algorithm SHA256).Hash}
    }
)
$logFile = Join-Path $PlayerRoot 'output_log.txt'
$unity = if (Test-Path -LiteralPath $logFile) {
    $str = Get-Content -LiteralPath $logFile -Raw -Encoding UTF8
    [pscustomobject]@{
        Modified=(Get-Item -LiteralPath $logFile).LastWriteTime.ToString('s')
        SteamExecution=($str -match '(?m)^\s*Steam execution\s*$')
        SteamErrors=[regex]::Matches($str,'(?im)^.*(?:SteamAPI_Init\(\) failed|Invalid Steam execution|Steam.*(?:wrong version|could not load|failed|error)|Cannot delete steam_appid).*$').Count
        ExceptionLines=[regex]::Matches($str,'(?im)^.*\b\w*Exception\b.*$').Count
        ProfileLoaded=($str -match 'Profile loaded successfully')
        ProfileWarning=($str -match 'Profile has been tampered')
        MainMenu=($str -match 'Main menu enabled')
        LevelCompletion=($str -match 'Level complete!')
        MissionCompletions=[regex]::Matches($str,'(?im)mission complete!').Count
        LaunchingLines=[regex]::Matches($str,'(?im)^Launching\s*$').Count
    }
}
[pscustomobject]@{
    Snapshot = (Get-Date).ToString('s')
    AppID = 580720
    Running = [bool](Get-Process CD -ErrorAction SilentlyContinue)
    SteamAppIdTxtFound = Test-Path -LiteralPath "$GameRoot\steam_appid.txt"
    LocalAccountCaches = $cache
    CachedStats = $stats
    ProtectedFiles = $originals
    CloudFolders = @(Get-ChildItem "$SteamRoot\userdata\*\580720" -Directory -ErrorAction SilentlyContinue).Count
    ProcessRecords = @(Get-LogExcerpts 'gameprocess_log.txt')
    StatisticsRecords = @(Get-LogExcerpts 'stats_log.txt')
    CloudRecords = @(Get-LogExcerpts 'cloud_log.txt')
    UnityLog = $unity
} | ConvertTo-Json -Depth 6
