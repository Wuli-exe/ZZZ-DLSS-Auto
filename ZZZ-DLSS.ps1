# ZZZ DLSS startup workaround - community beta 3.0.0
param([ValidateSet('Install','Monitor','Uninstall','Test')][string]$Mode='Install')
$ErrorActionPreference='Stop'
$root=Join-Path $env:LOCALAPPDATA 'ZZZ-DLSS-Reset'
$installed=Join-Path $root 'ZZZ-DLSS.ps1'
$settingsPath=Join-Path $root 'settings.json'
$task='ZZZ-DLSS-Reset'
$patterns=@('00344CD1B654D1A3CEB55447(58|59)63D0BF0E67D0904D45CEBF42','D1840C47CEBF424A45D1BB54(64|65)63D19C54D1A3CEB54E47494E')
$off=@(0x59,0x65)
function Running { [bool](Get-Process -Name ZenlessZoneZero -ErrorAction SilentlyContinue) }
function Log($s) { Add-Content -LiteralPath (Join-Path $root 'monitor.log') -Value ("{0:u} {1}" -f (Get-Date),$s) }
function ValidateGamePath([string]$candidate) {
 if([string]::IsNullOrWhiteSpace($candidate)){throw '未选择游戏。'}
 $exeItem=Get-Item -LiteralPath $candidate -ErrorAction Stop
 if($exeItem.PSIsContainer -or $exeItem.Name -ne 'ZenlessZoneZero.exe'){throw '请选择 ZenlessZoneZero.exe，不是米游社启动器。'}
 if($exeItem.FullName -notmatch '^[A-Za-z]:[\\]'){throw '只支持本地磁盘安装。'}
 $configFile=Join-Path $exeItem.DirectoryName 'ZenlessZoneZero_Data\Persistent\LocalStorage\GENERAL_DATA.bin'
 if(-not (Test-Path -LiteralPath $configFile -PathType Leaf)){throw '未找到 GENERAL_DATA.bin；请先启动一次游戏并正常退出。'}
 [pscustomobject]@{Exe=$exeItem.FullName;Config=$configFile}
}
function SelectGamePath {
 Add-Type -AssemblyName System.Windows.Forms
 $dialog=New-Object System.Windows.Forms.OpenFileDialog
 try{
  $dialog.Title='选择绝区零游戏本体 ZenlessZoneZero.exe'
  $dialog.Filter='绝区零游戏本体 (ZenlessZoneZero.exe)|ZenlessZoneZero.exe'
  $dialog.CheckFileExists=$true
  if(Test-Path -LiteralPath $settingsPath){
   try{
    $previous=Get-Content -LiteralPath $settingsPath -Raw | ConvertFrom-Json
    $previousDir=Split-Path -Parent ([string]$previous.GameExe)
    if(Test-Path -LiteralPath $previousDir -PathType Container){$dialog.InitialDirectory=$previousDir}
   }catch{}
  }
  if($dialog.ShowDialog() -ne [System.Windows.Forms.DialogResult]::OK){throw '已取消，未安装。'}
  ValidateGamePath $dialog.FileName
 }finally{$dialog.Dispose()}
}
function ReadConfig {
 $item=Get-Item -LiteralPath $file
 if($item.Length -le 0 -or $item.Length -gt 1048576){throw 'Config size unsupported; no changes made.'}
 $bytes=[IO.File]::ReadAllBytes($file)
 $hex=[BitConverter]::ToString($bytes).Replace('-','')
 $positions=@()
 for($i=0;$i -lt 2;$i++){
  $m=[regex]::Matches($hex,$patterns[$i])
  if($m.Count -ne 1 -or ($m[0].Groups[1].Index % 2)){throw 'Config signature mismatch; no changes made.'}
  $positions+= [int]($m[0].Groups[1].Index / 2)
 }
 if($positions[0] -eq $positions[1]){throw 'Config positions overlap; no changes made.'}
 [pscustomobject]@{Bytes=$bytes;Hex=$hex;Positions=$positions;IsOff=($bytes[$positions[0]] -eq $off[0] -and $bytes[$positions[1]] -eq $off[1])}
}
function Patch([bool]$dry) {
 if(Running){return 'Game running; skipped'}
 $cfg=ReadConfig
 if($cfg.IsOff){return 'Already OFF'}
 if($dry){return 'Both signatures verified; reset available'}
 $bytes=$cfg.Bytes
 for($i=0;$i -lt 2;$i++){ $bytes[$cfg.Positions[$i]]=[byte]$off[$i] }
 $tmp=$file+'.dlssreset.'+[Guid]::NewGuid().ToString('N')+'.tmp'
 $backup=$file+'.dlssreset.bak'
 $firstBackup=$file+'.dlssreset.first.bak'
 try {
  [IO.File]::WriteAllBytes($tmp,$bytes)
  if((Running) -or ([BitConverter]::ToString([IO.File]::ReadAllBytes($file)).Replace('-','') -ne $cfg.Hex)){return 'Game or file changed; skipped'}
  if(-not (Test-Path -LiteralPath $firstBackup)){[IO.File]::Copy($file,$firstBackup,$false)}
  if((Running) -or ([BitConverter]::ToString([IO.File]::ReadAllBytes($file)).Replace('-','') -ne $cfg.Hex)){return 'Game or file changed; skipped'}
  [IO.File]::Replace($tmp,$file,$backup)
  return 'Reset successful; backup saved'
 } finally { if(Test-Path -LiteralPath $tmp){Remove-Item -LiteralPath $tmp -Force} }
}

function InitUI {
 Add-Type -AssemblyName System.Drawing
 Add-Type -Path (Join-Path $PSScriptRoot 'Screen.cs') -ReferencedAssemblies 'System.Drawing.dll'
 [ZzzScreen]::EnableDpiAwareness()
}
function Frame($proc) {
 if($proc.HasExited){throw 'Game exited'}
 if(([ZzzScreen]::GetAsyncKeyState(123) -band 0x8000) -ne 0){throw 'F12 cancelled'}
 $proc.Refresh()
 $h=$proc.MainWindowHandle
 if($h -eq [IntPtr]::Zero -or [ZzzScreen]::GetForegroundWindow() -ne $h){throw 'Game not foreground'}
 try{[ZzzScreen]::Capture($h,$proc.Id)}catch{if($_.Exception.Message -match 'Focus lost'){throw 'Game not foreground'};throw}
}
function Find($b,$name,$x0,$y0,$x1,$y1) {
 [ZzzScreen]::Find($b,(Join-Path $PSScriptRoot ('templates\'+$name+'.png')),$x0,$y0,$x1,$y1,($name -eq 'back'))
}
function Click($proc,$x,$y) {
 [ZzzScreen]::Click($proc.MainWindowHandle,$proc.Id,[int]$x,[int]$y)
 Start-Sleep -Milliseconds 250
}
function WaitImage($proc,$name,$x0,$y0,$x1,$y1,$seconds) {
 $until=(Get-Date).AddSeconds($seconds)
 do{
  $b=Frame $proc
  try{$m=Find $b $name $x0 $y0 $x1 $y1;if($m){return $m}}finally{$b.Dispose()}
  Start-Sleep -Milliseconds 120
 }while((Get-Date) -lt $until)
 throw ('Image not found: '+$name)
}
function WaitTitle($proc,$seconds,[bool]$enter=$false) {
 $until=(Get-Date).AddSeconds($seconds)
 do{
  if($proc.HasExited){throw 'Game exited'}
  if(([ZzzScreen]::GetAsyncKeyState(123) -band 0x8000) -ne 0){throw 'F12 cancelled'}
  $proc.Refresh()
  if($proc.MainWindowHandle -ne [IntPtr]::Zero -and [ZzzScreen]::GetForegroundWindow() -eq $proc.MainWindowHandle){
   try{$b=Frame $proc;try{
    $g=Find $b 'gear' 1900 830 1970 910
    $l=Find $b 'login' 920 910 1110 980
    if($g -and $l){if($enter){return $l}else{return $g}}
   }finally{$b.Dispose()}}catch{if($_.Exception.Message -notmatch 'Game not foreground|Focus lost|Unsupported resolution|Game window must cover|Window changed during capture'){throw}}
  }
  Start-Sleep -Milliseconds 850
 }while((Get-Date) -lt $until)
 throw 'Title screen timeout; no input sent'
}
function SetOption($proc,$label,$option) {
 $row=WaitImage $proc $label 450 120 520 990 12
 $ry=[int]$row[1]
 $valueTemplate=$option
 if($option -eq 'dlss'){$valueTemplate='dlss_value'}
 if($option -eq 'fg'){$valueTemplate='fg_value'}
 Log ('UI locating '+$label+' at y='+$ry)
 # Verify option is OFF before clicking; do not overwrite a user-selected alternative.
 $b=Frame $proc
 try{
  $currentRow=Find $b $label 450 120 520 990
  if(-not $currentRow){throw ('Setting row changed: '+$label)}
  $ry=[int]$currentRow[1]
  $already=Find $b $valueTemplate 1535 ($ry-22) 1620 ($ry+12)
  if($already){Log ('UI already enabled: '+$label);return}
  $isOff=Find $b 'off' 1535 ($ry-22) 1600 ($ry+12)
  if(-not $isOff){throw ('Expected OFF not recognized: '+$label)}
 }finally{$b.Dispose()}
 Click $proc 1730 $ry
 # The menu is centered on the right; the target is below the OFF row.
 $m=WaitImage $proc $option 1630 ([Math]::Max(100,$ry-260)) 1775 ([Math]::Min(1115,$ry+250)) 5
 Click $proc $m[0] $m[1]
 Log ('UI selected '+$option+'; verifying after scroll')
 # Match label and value on the SAME screenshot: the list can scroll after selection.
 $until=(Get-Date).AddSeconds(12)
 do{
  $b=Frame $proc
  try{
   $row=Find $b $label 450 120 520 990
   if($row){
    $ry=[int]$row[1]
    $value=Find $b $valueTemplate 1535 ($ry-25) 1620 ($ry+12)
    if($value){Log ('UI verified '+$label+' at y='+$ry);return}
   }
  }finally{$b.Dispose()}
  Start-Sleep -Milliseconds 120
 }while((Get-Date) -lt $until)
 throw ('Selected value not verified: '+$label)
}

function WaitWorld($proc,$seconds) {
 $until=(Get-Date).AddSeconds($seconds)
 $stable=0
 $focusLostSince=$null
 do{
  # Loading can temporarily hide the game window or transfer foreground focus.
  # Only wait here; never activate a window or send input while unfocused.
  try{$b=Frame $proc}catch{
   if($_.Exception.Message -notmatch 'Game not foreground|Unsupported resolution|Game window must cover|Window changed during capture'){throw}
   $stable=0
   if($null -eq $focusLostSince){
    $focusLostSince=Get-Date
    Log ('Loading: waiting for valid foreground game window (no input): '+$_.Exception.Message)
   }
   if(((Get-Date)-$focusLostSince).TotalSeconds -ge 30){throw 'Game window not ready for 30 seconds; stopped'}
   Start-Sleep -Milliseconds 500
   continue
  }
  try{
   if($null -ne $focusLostSince){
    Log 'Loading: game foreground restored; resuming HUD detection.'
    $focusLostSince=$null
   }
   $ne=Find $b 'hud_ne' 95 40 135 85
   $tab=Find $b 'hud_tab' 55 1075 100 1110
   if($ne -and $tab){
    if($stable -eq 0){Log 'Street HUD first detected; confirming.'}
    $stable++
   }else{$stable=0}
   if($stable -ge 3){return}
  }finally{$b.Dispose()}
  if($stable -gt 0){Start-Sleep -Milliseconds 250}else{Start-Sleep -Milliseconds 500}
 }while((Get-Date) -lt $until)
 throw 'Street HUD not detected; no further input'
}
function WaitMenu($proc,$seconds=12) {
 $until=(Get-Date).AddSeconds($seconds)
 do{
  $b=Frame $proc
  try{
   $g=Find $b 'menu_gear' 600 980 640 1030
   $m=Find $b 'menu_mail' 465 985 510 1035
   $back=Find $b 'back' 60 10 120 60
   if($g -and ($m -or $back)){return $g}
  }finally{$b.Dispose()}
  Start-Sleep -Milliseconds 160
 }while((Get-Date) -lt $until)
 return $null
}
# No blind double-Esc: detect the current screen before every input.
function ScreenState($proc) {
 $b=Frame $proc
 try{
  $ne=Find $b 'hud_ne' 95 40 135 85
  $tab=Find $b 'hud_tab' 55 1075 100 1110
  if($ne -and $tab){return 'Street'}
  $back=Find $b 'back' 60 10 120 60
  $homeIconMatch=Find $b 'home' 190 20 235 60
  if($back -and $homeIconMatch){
   $row=Find $b 'world_frame' 450 120 520 990
   if($row){return 'Settings'}
  }
  $gear=Find $b 'menu_gear' 600 980 640 1030
  $mail=Find $b 'menu_mail' 465 985 510 1035
  if($gear -and ($mail -or $back)){return 'Menu'}
  return 'Unknown'
 }finally{$b.Dispose()}
}
function WaitReturnState($proc,$from,$seconds) {
 $until=(Get-Date).AddSeconds($seconds)
 $last='Unknown'
 $stable=0
 do{
  $state=ScreenState $proc
  if($state -eq $last){$stable++}else{$last=$state;$stable=1}
  if($stable -ge 2 -and ($state -eq 'Street' -or ($from -eq 'Settings' -and $state -eq 'Menu'))){return $state}
  Start-Sleep -Milliseconds 160
 }while((Get-Date) -lt $until)
 if($stable -ge 2 -and $last -eq $from){return $from}
 return 'Unknown'
}
function ReturnToStreet($proc) {
 $state=ScreenState $proc
 for($step=0;$step -lt 2;$step++){
  if($state -eq 'Street'){break}
  if($state -ne 'Settings' -and $state -ne 'Menu'){throw 'Return stopped: current screen not verified'}
  $from=$state
  Log ('Returning from '+$from+' via Esc scan code.')
  try{[ZzzScreen]::Escape($proc.MainWindowHandle,$proc.Id)}catch{
   if($_.Exception.Message -match 'Focus lost|F12'){throw}
   Log ('Return Esc input error: '+$_.Exception.Message)
  }
  $state=WaitReturnState $proc $from 5
  if($state -eq $from){
   if((ScreenState $proc) -ne $from){throw 'Return screen changed before retry'}
   Log ('Still on '+$from+'; trying Esc virtual key once.')
   [ZzzScreen]::EscapeLegacy($proc.MainWindowHandle,$proc.Id)
   $state=WaitReturnState $proc $from 5
  }
  if($state -eq $from -or $state -eq 'Unknown'){throw ('Return stopped after Esc from '+$from)}
  Log ('Return screen verified: '+$state)
 }
 if($state -ne 'Street'){throw 'Street HUD not confirmed after return'}
 # Two positive HUD observations before declaring success.
 if((WaitReturnState $proc 'Menu' 4) -ne 'Street'){throw 'Street HUD not stable after return'}
 Log 'Returned to street; startup automation finished.'
}

function EnableUI($proc){
 $entry=WaitTitle $proc 180 $true
 Click $proc $entry[0] $entry[1]
 Log 'Clicked Enter Game; waiting for street HUD.'
 WaitWorld $proc 180
 Log 'Street HUD stable; opening menu.'
 try{[ZzzScreen]::Escape($proc.MainWindowHandle,$proc.Id);Log 'Sent Esc scan code.'}catch{if($_.Exception.Message -match 'Focus lost|F12'){throw};Log ('Esc input error: '+$_.Exception.Message)}
 Start-Sleep -Milliseconds 250
 $gear=WaitMenu $proc 6
 if(-not $gear){
  $b=Frame $proc
  try{
   $ne=Find $b 'hud_ne' 95 40 135 85
   $tab=Find $b 'hud_tab' 55 1075 100 1110
  }finally{$b.Dispose()}
  if(-not ($ne -and $tab)){throw 'Pause menu not detected; street HUD no longer visible; stopped'}
  Log 'Street HUD still present; trying Esc virtual key once.'
  [ZzzScreen]::EscapeLegacy($proc.MainWindowHandle,$proc.Id)
  Start-Sleep -Milliseconds 250
  $gear=WaitMenu $proc 8
 }
 if(-not $gear){throw 'Pause menu not detected after two attempts'}
 Log 'Pause menu verified.'
 Click $proc $gear[0] $gear[1]
 $null=WaitImage $proc 'home' 190 20 235 60 10
 $null=WaitImage $proc 'back' 60 10 120 60 8
 $fr=WaitImage $proc 'world_frame' 450 120 520 990 12
 $ry=[int]$fr[1]
 $b=Frame $proc
 try{$fgAlready=Find $b 'fg_value' 1535 ($ry-25) 1620 ($ry+12)}finally{$b.Dispose()}
 if(-not $fgAlready){
  SetOption $proc 'world_super' 'dlss'
  SetOption $proc 'world_frame' 'fg'
 }else{Log 'Frame generation already enabled; DLSS locked by game.'}
 Log 'DLSS and frame generation verified in street settings.'
 ReturnToStreet $proc
}

function GetOwnedTask {
 $existing=Get-ScheduledTask -TaskPath '\' -TaskName $task -ErrorAction SilentlyContinue
 if(-not $existing){return}
 $owner=[string]$existing.Principal.UserId
 $identity=[Security.Principal.WindowsIdentity]::GetCurrent()
 if($owner -ne $identity.Name -and $owner -ne $identity.User.Value){
  try{$ownerSid=([Security.Principal.NTAccount]::new($owner)).Translate([Security.Principal.SecurityIdentifier]).Value}catch{throw '无法确认旧任务所属账户，已停止。'}
  if($ownerSid -ne $identity.User.Value){throw '发现其他 Windows 用户的同名任务，不会覆盖。'}
 }
 $existing
}
function StopOwnedTask {
 $existing=GetOwnedTask
 if(-not $existing){return}
 if($existing.State -eq 'Running'){Stop-ScheduledTask -TaskPath '\' -TaskName $task}
 $deadline=(Get-Date).AddSeconds(8)
 do{
  $existing=GetOwnedTask
  if(-not $existing -or $existing.State -ne 'Running'){return}
  Start-Sleep -Milliseconds 200
 }while((Get-Date) -lt $deadline)
 throw '旧任务尚未停止。请稍后重试。'
}
# Installation and monitoring are intentionally per-user and entirely offline.
if($Mode -eq 'Uninstall'){
 StopOwnedTask
 $existingTask=GetOwnedTask
 if($existingTask){Unregister-ScheduledTask -TaskPath '\' -TaskName $task -Confirm:$false}
 Write-Host '已停用并移除定时任务。游戏配置、备份、安装记录及日志均保留。'
 exit
}
if($Mode -eq 'Install' -or $Mode -eq 'Test'){
 if(Running){throw '请正常退出绝区零，再执行安装或检测。'}
 Write-Host '绝区零 DLSS 屏闪辅助工具 V3.0 公开测试版'
 Write-Host '支持范围：国服中文键鼠界面、DX12、全屏16:9；1080p/4K为实验适配。'
 Write-Host '请先手动关闭 DLSS 超分辨率和帧生成，然后正常退出游戏。'
 Write-Host '接下来请选择游戏本体 ZenlessZoneZero.exe。'
 $selected=SelectGamePath
 $gameExe=$selected.Exe
 $file=$selected.Config
 try{$cfg=ReadConfig}catch{throw ('配置不兼容或无法读取：'+$_.Exception.Message+'。请勿强行修改。')}
 if(-not $cfg.IsOff){throw '已识别配置，但初始状态不是双关闭。请在游戏内手动关闭 DLSS 和帧生成，正常退出后重试。'}
 InitUI
 Write-Host '配置签名及双关闭状态验证通过；识别组件编译完成。'
 if($Mode -eq 'Test'){Write-Host '检测完成（仅验证配置和编译，未写入游戏配置或系统任务）。';exit}
 Write-Host '安装将创建当前用户的开机登录计划任务，退出游戏时只重置通过校验的两个字节。'
 Write-Host '工具会在游戏前台自动进入游戏及修改画面设置；按住 F12 可取消。非官方工具，无法保证账号安全。'
 Write-Host '仅支持已验证的配置结构；匹配失败时停止，后续更新可能不兼容。'
 if((Read-Host '确认安装？输入 YES 继续') -cne 'YES'){Write-Host '已取消，未安装。';exit}
 if(Running){throw '检测到游戏已启动，未安装。'}
 $cfg=ReadConfig
 if(-not $cfg.IsOff){throw '配置已经变化，请重新检测。'}
 New-Item -ItemType Directory -Path $root -Force | Out-Null
 StopOwnedTask
 if($PSCommandPath -ne $installed){Copy-Item -LiteralPath $PSCommandPath -Destination $installed -Force}
 if($PSScriptRoot -ne $root){
  Copy-Item -LiteralPath (Join-Path $PSScriptRoot 'Screen.cs') -Destination $root -Force
  New-Item -ItemType Directory -Path (Join-Path $root 'templates') -Force | Out-Null
  Get-ChildItem -LiteralPath (Join-Path $PSScriptRoot 'templates') -Filter '*.png' | Copy-Item -Destination (Join-Path $root 'templates') -Force
 }
 [pscustomobject]@{GameExe=$gameExe;Version='3.0.0-beta'} | ConvertTo-Json | Set-Content -LiteralPath $settingsPath -Encoding UTF8
 $user=[Security.Principal.WindowsIdentity]::GetCurrent().Name
 $exe=Join-Path $PSHOME 'powershell.exe'
 $action=New-ScheduledTaskAction -Execute $exe -Argument ('-NoProfile -WindowStyle Hidden -ExecutionPolicy Bypass -File "'+$installed+'" -Mode Monitor')
 $trigger=New-ScheduledTaskTrigger -AtLogOn -User $user
 $principal=New-ScheduledTaskPrincipal -UserId $user -LogonType Interactive -RunLevel Limited
 $settings=New-ScheduledTaskSettingsSet -ExecutionTimeLimit ([TimeSpan]::Zero) -MultipleInstances IgnoreNew -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries
 Register-ScheduledTask -TaskPath '\' -TaskName $task -Action $action -Trigger $trigger -Principal $principal -Settings $settings -Force | Out-Null
 Start-ScheduledTask -TaskPath '\' -TaskName $task
 Write-Host '安装完成。现在可以正常启动绝区零。'
 exit
}
if($Mode -eq 'Monitor'){
 Log 'V3.0.0-beta monitor started.'
 try{
  $saved=Get-Content -LiteralPath $settingsPath -Raw | ConvertFrom-Json
  $selected=ValidateGamePath ([string]$saved.GameExe)
  $gameExe=$selected.Exe
  $file=$selected.Config
 }catch{Log ('Monitor stopped: '+$_.Exception.Message);exit 1}
 $pending=$true
 $seen=0
 $uiReady=$false
 try{InitUI;$uiReady=$true}catch{Log ('UI unavailable: '+$_.Exception.Message)}
 while($true){
  if(Running){
   $pending=$true
   $procs=@(Get-Process -Name ZenlessZoneZero -ErrorAction SilentlyContinue)
   if($procs.Count -eq 1){
    $proc=$procs[0]
    if($proc.Id -ne $seen){
     $seen=$proc.Id
     if($uiReady){
      try{
       if([string]::IsNullOrWhiteSpace($proc.Path) -or -not [string]::Equals($proc.Path,$gameExe,[StringComparison]::OrdinalIgnoreCase)){throw 'Game executable path not verified'}
       $cfg=ReadConfig
       if(-not $cfg.IsOff){throw 'Startup config not OFF; skipping automation. Close game and restart after reset.'}
       EnableUI $proc
      }catch{Log ('UI stopped: '+$_.Exception.Message)}
     }
    }
   }
  }
  elseif($pending){
   if($seen -ne 0){Start-Sleep -Seconds 3}
   if(-not (Running)){
    try{Log (Patch $false)}catch{Log ('Reset stopped: '+$_.Exception.Message)}
    $pending=$false
    $seen=0
   }
  }
  Start-Sleep -Seconds 2
 }
}
