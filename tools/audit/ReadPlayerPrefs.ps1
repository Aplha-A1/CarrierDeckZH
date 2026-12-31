[CmdletBinding()]
param()
# Read-only. This script should run under the account that launches the game.
# No values or session identifiers are exported, only names and SHA-256.
$ErrorActionPreference = 'Stop'
$key = [Microsoft.Win32.Registry]::CurrentUser.OpenSubKey('Software\Every Single Soldier\Carrier Deck', $false)
if ($null -eq $key) { throw 'Carrier Deck PlayerPrefs unavailable for this user.' }
$sha = [System.Security.Cryptography.SHA256]::Create()
try {
    foreach ($name in ($key.GetValueNames() | Sort-Object)) {
        if ($name -match '^unity\.(cloud_userid|player_session_count|player_sessionid)_h\d+$') { continue }
        $kind = $key.GetValueKind($name).ToString()
        $value = $key.GetValue($name, $null, [Microsoft.Win32.RegistryValueOptions]::DoNotExpandEnvironmentNames)
        [byte[]]$bytes = switch ($kind) {
            Binary { $value }
            DWord { [BitConverter]::GetBytes([int]$value) }
            QWord { [BitConverter]::GetBytes([long]$value) }
            String { [Text.Encoding]::Unicode.GetBytes($value) }
            default { throw "Unsupported registry data type $kind for $name" }
        }
        $group = if ($name -like 'CarrierDeckProfile_h*') { 'Profile' }
            elseif ($name -like 'Level_*') { 'Campaign' }
            else { 'Settings' }
        [pscustomobject]@{
            Group = $group
            Key = $name
            Type = $kind
            SHA256 = [BitConverter]::ToString($sha.ComputeHash($bytes)).Replace('-', '')
        }
    }
}
finally {
    $sha.Dispose()
    $key.Dispose()
}
