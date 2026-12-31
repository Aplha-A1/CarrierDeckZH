param([Parameter(Mandatory=$true)][string]$Root)
$ErrorActionPreference='Stop'
Set-Location (Split-Path $PSScriptRoot -Parent)
$csc="$env:windir\Microsoft.NET\Framework64\v4.0.30319\csc.exe"
$d=Join-Path $Root 'CD_Data'
$m=Join-Path $d 'Managed'
New-Item -ItemType Directory -Force 'extracted','reports','build' | Out-Null
if(!(Test-Path 'build\loader\BepInEx\core\Mono.Cecil.dll')){ throw 'Run Build.ps1 with the offline dependency first.' }
Copy-Item build\loader\BepInEx\core\Mono.Cecil.dll build\Mono.Cecil.dll
& $csc /nologo /out:build\ReadAssets.exe tools\ReadAssets.cs
if($LASTEXITCODE){ throw 'Asset reader build failed' }
& $csc /nologo /out:build\ReadIL.exe /r:build\Mono.Cecil.dll tools\ReadIL.cs
if($LASTEXITCODE){ throw 'IL reader build failed' }
& .\build\ReadAssets.exe $d
if($LASTEXITCODE){ throw 'Unsupported Unity format' }
& .\build\ReadIL.exe "$m\Assembly-CSharp.dll" "$m\Assembly-CSharp-firstpass.dll" "$m\UnityEngine.UI.dll"
if($LASTEXITCODE){ throw 'IL read failed' }
& .\tools\audit\ReviewIL.ps1 | Export-Csv reports\game-calls.csv -Encoding UTF8 -NoTypeInformation
