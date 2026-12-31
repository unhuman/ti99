<#
  Own Classic99 instance (touches no other Classic99 window): load -Rom, start it, press the keys of -Steps, a picture after each, into -OutDir.
  Closes the instance unless -Keep.
#>
param([Parameter(Mandatory=$true)][string]$Rom,[Parameter(Mandatory=$true)][string]$OutDir,[int]$TitleWaitMs=4000,[switch]$Keep,
      [string]$Steps='51*120@1500,44*120@500,51*120@800,51*120@2500,45*900@200,51*500@600,53*700@200,51*80@900,50@800,50@900')
$ErrorActionPreference='Stop'
$Rom=(Resolve-Path -LiteralPath $Rom).Path
$repo=Split-Path (Split-Path (Split-Path $PSScriptRoot))   # AI-Games
Add-Type @"
using System;
using System.Runtime.InteropServices;
public class SM99 {
    public delegate bool EnumProc(IntPtr h, IntPtr p);
    [DllImport("user32.dll")] public static extern bool EnumWindows(EnumProc cb, IntPtr p);
    [DllImport("user32.dll")] public static extern uint GetWindowThreadProcessId(IntPtr h, out uint pid);
    [DllImport("user32.dll")] public static extern bool IsWindowVisible(IntPtr h);
    [DllImport("user32.dll")] public static extern IntPtr GetMenu(IntPtr h);
    [DllImport("user32.dll")] public static extern bool SetForegroundWindow(IntPtr h);
    [DllImport("user32.dll")] public static extern bool ShowWindow(IntPtr h, int cmd);
    [DllImport("user32.dll")] public static extern void keybd_event(byte vk, byte scan, uint flags, IntPtr extra);
    [DllImport("user32.dll")] public static extern uint MapVirtualKey(uint code, uint type);
}
"@
New-Item -ItemType Directory -Force $OutDir | Out-Null; $OutDir=(Resolve-Path -LiteralPath $OutDir).Path
$work=Join-Path $OutDir 'emu'
New-Item -ItemType Directory -Force $work | Out-Null
Copy-Item (Join-Path $repo 'classic99.ini') (Join-Path $work 'classic99.ini') -Force
$emulator=Join-Path $env:USERPROFILE 'Downloads/classic99/classic99.exe'
$p=Start-Process -FilePath $emulator -WorkingDirectory $work -WindowStyle Normal -PassThru
[void]$p.WaitForInputIdle(3000)
& (Join-Path $repo 'tools/classic99-load.ps1') -ProcessId $p.Id -Rom $Rom -LoadTimeoutMs 3000
$script:win=[IntPtr]::Zero; $script:want=$p.Id
$cb=[SM99+EnumProc]{ param($h,$x); $q=0; [void][SM99]::GetWindowThreadProcessId($h,[ref]$q)
  if($q -eq $script:want -and [SM99]::IsWindowVisible($h) -and [SM99]::GetMenu($h) -ne [IntPtr]::Zero){$script:win=$h}; return $true }
[void][SM99]::EnumWindows($cb,[IntPtr]::Zero)
if($script:win -eq [IntPtr]::Zero){ throw 'no window' }
function Down([int]$vk){ $sc=[byte][SM99]::MapVirtualKey($vk,0); [SM99]::keybd_event($vk,$sc,0,[IntPtr]::Zero) }
function Up([int]$vk){ $sc=[byte][SM99]::MapVirtualKey($vk,0); [SM99]::keybd_event($vk,$sc,2,[IntPtr]::Zero) }
function Key([int]$vk,[int]$hold=150){ [void][SM99]::SetForegroundWindow($script:win); Down $vk; Start-Sleep -Milliseconds $hold; Up $vk }
function Shot([string]$name){ & (Join-Path $repo 'games/Choplifter/tools/capture.ps1') -ProcessId $p.Id -Out (Join-Path $OutDir $name) -SettleMs 0 | Out-Null }
[void][SM99]::ShowWindow($script:win,9)
[SM99]::keybd_event(0x12,0,0,[IntPtr]::Zero); [SM99]::keybd_event(0x12,0,2,[IntPtr]::Zero)
[void][SM99]::SetForegroundWindow($script:win)
Start-Sleep -Milliseconds 1500
Key 0x20; Start-Sleep -Milliseconds 1500        # TI title: any key
Key 0x32; Start-Sleep -Milliseconds $TitleWaitMs  # menu: 2 = the cart
Shot '00_title.png'
$n=0
foreach($step in $Steps.Split(',')){              # VK[*holdMs][@waitMs], hex key codes; every step ends in a picture
  $w=700; $h=150; if($step -match '@(\d+)'){ $w=[int]$matches[1] }; if($step -match '\*(\d+)'){ $h=[int]$matches[1] }
  if($step -match '^([0-9A-Fa-f]{2})'){ Key ([Convert]::ToInt32($matches[1],16)) $h }
  Start-Sleep -Milliseconds $w; $n++; Shot ('{0:D2}_{1}.png' -f $n,($step -replace '[^0-9A-Fa-f]','_'))
}
Write-Output ('probe PID {0} ROM {1} SHA256 {2}' -f $p.Id,$Rom,(Get-FileHash -LiteralPath $Rom -Algorithm SHA256).Hash)
if(-not $Keep){ Stop-Process -Id $p.Id -Force }
