#requires -Version 5.1
param([string]$BuildDir='build\trial',[string]$Out='release')
$ErrorActionPreference='Stop'
Set-Location (Split-Path -Parent $PSScriptRoot)
Add-Type -AssemblyName System.IO.Compression
Add-Type -AssemblyName System.IO.Compression.FileSystem
$built=(Resolve-Path -LiteralPath $BuildDir).Path
$tools=(Resolve-Path -LiteralPath tools\deploy).Path
$entries=[ordered]@{}
foreach ($file in (Get-ChildItem -LiteralPath (Join-Path $built 'payload') -Recurse -File -Force)) {
    $rel=$file.FullName.Substring($built.Length+1).Replace('\','/')
    if($file.Attributes -band [IO.FileAttributes]::ReparsePoint -or
       $rel -notmatch '^payload/(winhttp\.dll|\.doorstop_version|doorstop_config\.ini|BepInEx/core/[a-z0-9.]+\.dll|BepInEx/plugins/CarrierDeckZH/(CarrierDeckZH\.dll|translations/[a-z]+\.tsv))$') {throw "Unexpected payload $rel"}
    $entries.Add($rel,$file.FullName)
}
if ($entries.Count -ne 21) { throw 'Expected 21 payload files' }
$entries.Add('original.csv',(Resolve-Path -LiteralPath 'backup\original.csv').Path)
foreach ($name in 'Manage.ps1','管理说明.md','使用说明.md','1-安装汉化.cmd','2-禁用汉化.cmd','3-启用汉化.cmd','4-卸载汉化.cmd','5-检查完整性.cmd') {
    $entries.Add($name,(Join-Path $tools $name))
}
foreach ($folder in 'notices','glossary') {
    foreach ($name in 'README.md','BepInEx.txt','Doorstop.txt','Harmony.txt','HarmonyX.txt','Mono-Cecil.txt','MonoMod.txt','terms.tsv') {
        $path=Join-Path $folder $name
        if(Test-Path -LiteralPath $path -PathType Leaf){$entries.Add("$folder/$name",(Resolve-Path -LiteralPath $path).Path)}
    }
}
$destination=(New-Item -ItemType Directory -Path $Out -Force).FullName
$package=Join-Path $destination 'CarrierDeckZH-1.0.1.zip'
if(Test-Path -LiteralPath $package){throw 'Archive exists. Specify a new output directory.'}
$zip=[IO.Compression.ZipFile]::Open($package,[IO.Compression.ZipArchiveMode]::Create,[Text.Encoding]::UTF8)
try{
    foreach ($rel in ($entries.Keys|Sort-Object)) {
        $entry=$zip.CreateEntry("CarrierDeckZH-1.0.1/$rel")
        $entry.LastWriteTime=[DateTimeOffset]::new(2000,1,1,0,0,0,[TimeSpan]::Zero)
        $inputFile=[IO.File]::OpenRead($entries[$rel])
        try { $outputFile=$entry.Open(); try {$inputFile.CopyTo($outputFile)} finally {$outputFile.Dispose()} } finally {$inputFile.Dispose()}
    }
}finally{$zip.Dispose()}
Get-FileHash -LiteralPath $package -Algorithm SHA256
