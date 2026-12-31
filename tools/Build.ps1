param([Parameter(Mandatory=$true)][string]$Root,[string]$Out='build\trial')
$ErrorActionPreference='Stop'
Set-Location (Split-Path $PSScriptRoot -Parent)
$csc="$env:windir\Microsoft.NET\Framework64\v4.0.30319\csc.exe"
$core='build\loader\BepInEx\core'
$m=Join-Path $Root 'CD_Data\Managed'
if((Get-FileHash 'build\BepInEx.zip').Hash -ne '6c57a714a892efb4e9e1fef63d608a3391f30ec984031c465404e4ee381a0755'){throw 'BepInEx 5.4.23.6 x64 expected'}
if(!(Test-Path $core)){Expand-Archive 'build\BepInEx.zip' 'build\loader'}
$refs=@("$m\mscorlib.dll","$m\System.dll","$m\System.Core.dll","$core\BepInEx.dll","$core\0Harmony.dll","$m\UnityEngine.dll","$m\UnityEngine.UI.dll","$m\UnityEngine.CoreModule.dll","$m\UnityEngine.UIModule.dll","$m\UnityEngine.TextRenderingModule.dll","$m\UnityEngine.SharedInternalsModule.dll")
& $csc /nologo /noconfig /nostdlib+ /target:library /optimize+ /out:build\CarrierDeckZH.dll ($refs|ForEach-Object {"/reference:$_"}) src\Lexicon.cs src\Plugin.cs
if($LASTEXITCODE){throw 'Compilation failed'}
$payload=Join-Path $Out 'payload'
$plugin=Join-Path $payload 'BepInEx\plugins\CarrierDeckZH'
New-Item -ItemType Directory -Path "$payload\BepInEx\core","$plugin\translations" -Force | Out-Null
Copy-Item -Path 'tools\deploy\*','backup\original.csv' -Destination $Out
Copy-Item -Path 'build\loader\winhttp.dll','build\loader\doorstop_config.ini','build\loader\.doorstop_version' -Destination $payload
Copy-Item -Path "$core\*.dll" -Destination "$payload\BepInEx\core"
Copy-Item 'build\CarrierDeckZH.dll' -Destination $plugin
Copy-Item 'translations\*.tsv' -Destination "$plugin\translations"
Write-Host "Created $Out"

