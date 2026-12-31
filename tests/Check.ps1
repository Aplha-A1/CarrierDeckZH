$ErrorActionPreference='Stop'
Set-Location (Split-Path $PSScriptRoot -Parent)
$csc="$env:windir\Microsoft.NET\Framework64\v4.0.30319\csc.exe"
& $csc /nologo /out:build\LexiconTests.exe src\Lexicon.cs tests\LexiconTests.cs
if($LASTEXITCODE){throw 'Test compilation failed'}
& .\build\LexiconTests.exe | Tee-Object -FilePath reports\tests.txt
if($LASTEXITCODE){throw 'Dictionary tests failed'}
Add-Type -Path (Resolve-Path 'src\Lexicon.cs')
$lex=New-Object CarrierDeckZH.Lexicon -ArgumentList (Resolve-Path translations).Path
$names=@{}
Get-Content 'extracted/names.tsv' -Encoding utf8 | ForEach-Object {
    $a=$_.Split([char]9)
    if($a[2] -eq '115'){$names[$a[1]]=$a[3]}
}
$items=Import-Csv 'extracted/assets.tsv' -Delimiter ([char]9) -Encoding utf8
$coverage=foreach ($r in $items){
    $type=$names[$r.script]; $cat=''; $n=[int]$r.offset
    if($type -eq 'Text' -and $n -eq 252){$cat='UI'}
    if($r.file -eq 'sharedassets1.assets'){
        if($type -like 'Tutorial*Step' -and $n -ge 32){$cat=if($n -eq 32){'Tutorial-PC'}else{'Tutorial-touch'}}
        if($type -in 'CampaignLevelTemplate','CampaignLevelGroup' -and $n -gt 28){$cat=$type}
        if($type -eq 'QuickGameModeTemplate' -and $n -gt 28 -and $n -lt 100){$cat='Difficulty'}
        if($type -like '*AchievementData' -and $n -gt 28 -and $r.text -match '[a-zA-Z]'){$cat='Awards'}
    }
    if(!$cat){continue}
    $en=$r.text.Replace('\n',([string][char]10)).Replace('\r',([string][char]13))
    $translated=$lex.Render($en,$r.object)
    $status=if($translated){'Mapped'}elseif($en -match '^(Lorem ipsum|Tutorial message|Option A|Levelsfull|Stack Trace Goes Here|Log String goes here)'){'Placeholder'}elseif($en -match '^(AMP|CAP)$'){'Code'}elseif($en -notmatch '[a-zA-Z]'){'Numeric'}else{'Review'}
    [pscustomobject]@{Group=$cat;File=$r.file;ID=$r.id;Offset=$n;Control=$r.object;English=$r.text;Chinese=([string]$translated).Replace([string][char]13,'\r').Replace([string][char]10,'\n');Result=$status}
}
$coverage | Export-Csv reports\coverage.csv -NoTypeInformation -Encoding UTF8
$coverage | Group-Object Group,Result | Format-Table Name,Count
$coverage | Where-Object Result -eq 'Review' | Select-Object Group,Control,English
$coverage | Where-Object Result -ne 'Mapped' | Select-Object Group,File,ID,Control,English,Result | Export-Csv reports\excluded.csv -NoTypeInformation -Encoding UTF8
if(@($coverage | Where-Object {$_.Group -ne 'UI' -and $_.Result -eq 'Mapped'}).Count -ne 273){throw 'Review campaign, tutorial or award coverage'}

# 1.0.1 asset regression. Must not silently turn a known field into an unknown string.
if(@($coverage | Where-Object Result -eq 'Review').Count -or @($coverage | Where-Object Result -eq 'Mapped').Count -lt 434){throw 'UI coverage regression'}
$levels=$coverage | Where-Object Group -eq 'CampaignLevelTemplate' | Group-Object ID
if(@($levels).Count -ne 34){throw 'Expected 34 campaign levels'}
$n=0
foreach($level in $levels){
    $fields=@($level.Group | Sort-Object {[int]$_.Offset})
    if($fields.Count -ne 3){throw "Expected three fields $($level.Name)"}
    $text=($fields[0].English+"`n"+$fields[1].English).ToUpperInvariant()
    $expect=$fields[0].Chinese+"`n"+$fields[1].Chinese
    if($lex.Render($text,$null) -cne $expect){throw "Wrong level caption $text"}
    $n++
}
foreach($mode in 'QUICK GAME','SURVIVAL'){
    foreach($rank in 'LIEUTENANT','CAPTAIN','ADMIRAL'){
        $text=$mode+"`n"+$rank
        $expect=$lex.Render($mode,$null)+"`n"+$lex.Render($rank,$null)
        if($lex.Render($text,$null) -cne $expect){throw "Wrong mode caption $text"}
        $n++
    }
}
Write-Host "PASS $n combined captions"
$patterns=[ordered]@{
    'BEST: 00:00.12'='最佳：00:00.12'
    "<size=20>BEST</size>`n<color=#11aa00ff>1:29.00</color>"="<size=20>最佳</size>`n<color=#11aa00ff>1:29.00</color>"
    'DEFEAT 180 ENEMIES'='消灭 180 个目标'
    'F18 (Damaged)'='F18（受损）'
    'Hornet + 1'='“大黄蜂” + 1'
    'Catapult has malfunctioned! Sending a crew in to repair!'='弹射器发生故障！已派人抢修。'
    'A SH-60 has aborted landing!'='一架SH-60已中止着舰！'
    'A S18 has been shot down in combat with the enemy!'='一架S18在交战中被击落！'
    "We've lost a CH-46"='损失一架CH-46'
    'FLG mission queued.'='FLG 任务已加入队列。'
    'CAS mission queued. Aircraft required to leave the carrier.'='CAS 任务已加入队列。需派机离舰。'
    'SUB mission cancelled'='SUB 任务已取消'
    'RES mission complete!'='RES 任务完成！'
    'Version 1.1.4'='版本 1.1.4'
    'Unlocked level group 1, unlocked level 3'='已解锁第 1 海区第 3 关'
}
if($lex.Templates -ne $patterns.Count){throw 'Please add dynamic template test cases'}
foreach($t in $patterns.Keys){
    if($lex.Render($t,$null) -cne $patterns[$t]){throw "Template failed $t"}
}
Write-Host "PASS $($patterns.Count) dynamic template cases"
