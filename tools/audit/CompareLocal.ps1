[CmdletBinding()]
param(
    [string]$ReportDir,
    [ValidatePattern('^[a-zA-Z0-9_-]+$')][string]$Label='after',
    [switch]$Existing
)
# Run after a normal Steam exit as the same Windows user.
# The only writes are new snapshots inside ReportDir. This script never restores data.
$ErrorActionPreference='Stop'
if (!$ReportDir) { $ReportDir = Join-Path (Split-Path -Parent (Split-Path -Parent $PSScriptRoot)) 'reports' }
if ($Label -eq 'before') {throw 'Choose a distinct capture label.'}
$prePrefs = Import-Csv -LiteralPath "$ReportDir\prefs-before.csv" -Encoding UTF8
$preSteam = Get-Content -LiteralPath "$ReportDir\steam-before.json" -Encoding UTF8 -Raw | ConvertFrom-Json
$prefPath = Join-Path $ReportDir "prefs-$Label.csv"
$steamPath = Join-Path $ReportDir "steam-$Label.json"
if (!$Existing) {
    if ((Get-Process -Name CD -ErrorAction SilentlyContinue)) {throw 'Please wait for CD.exe to exit.'}
    if ((Test-Path -LiteralPath $prefPath) -or (Test-Path -LiteralPath $steamPath)) {throw 'Capture already exists. Use -Existing or choose another label.'}
    $prefs = & "$PSScriptRoot\ReadPlayerPrefs.ps1"
    $json = & "$PSScriptRoot\ReadSteamState.ps1"
    $prefs | Export-Csv -NoTypeInformation -NoClobber -Encoding UTF8 -LiteralPath $prefPath
    $json | Out-File -Encoding UTF8 -NoClobber -LiteralPath $steamPath
}
$prefs = Import-Csv -LiteralPath $prefPath -Encoding UTF8
$steam = Get-Content -LiteralPath $steamPath -Encoding UTF8 -Raw | ConvertFrom-Json
$accountOK = $preSteam.LocalAccountCaches.Count -eq 1 -and $steam.LocalAccountCaches.Count -eq 1
$before = $preSteam.LocalAccountCaches[0]
$after = $steam.LocalAccountCaches[0]
if ($steam.AppID -ne 580720 -or $preSteam.AppID -ne 580720 -or !$accountOK) {throw 'No unique local app cache for app 580720. Inspect the snapshots manually.'}
$changedPrefs = @(Compare-Object $prePrefs $prefs -Property Key,Type,SHA256 | Select-Object -ExpandProperty Key -Unique)
$changedFiles = @(Compare-Object $preSteam.ProtectedFiles $steam.ProtectedFiles -Property File,SHA256 | Select-Object -ExpandProperty File -Unique)
$changedStats = @(Compare-Object $preSteam.CachedStats $steam.CachedStats -Property Category,SHA256 | Select-Object -ExpandProperty Category -Unique)
$summary = [pscustomobject]@{
    BaselineTime = $preSteam.Snapshot
    SampleTime = $steam.Snapshot
    PlayerPrefsChecked = $prePrefs.Count
    ChangedPlayerPrefs = $changedPrefs
    ProtectedFilesChecked = $preSteam.ProtectedFiles.Count
    ChangedProtectedFiles = $changedFiles
    ChangedCachedStats = $changedStats
    SteamAppIdTxtFound = $steam.SteamAppIdTxtFound
    EarlierAchievements = "$($before.Achieved)/$($before.Total)"
    CurrentAchievements = "$($after.Achieved)/$($after.Total)"
    HighlightedIDsUnchanged = (($before.HighlightedUnlockedIDs -join '|') -ceq ($after.HighlightedUnlockedIDs -join '|'))
    EarlierPlaytimeMinutes = $before.PlaytimeMinutes
    CurrentPlaytimeMinutes = $after.PlaytimeMinutes
    NewSteamTracking = @($steam.ProcessRecords | Where-Object {$_ -notin $preSteam.ProcessRecords})
    NewSteamStatistics = @($steam.StatisticsRecords | Where-Object {$_ -notin $preSteam.StatisticsRecords})
    UnityLogUpdated = ($steam.UnityLog.Modified -gt $preSteam.UnityLog.Modified)
    LastUnityLog = $steam.UnityLog
}
$summary | ConvertTo-Json -Depth 6

