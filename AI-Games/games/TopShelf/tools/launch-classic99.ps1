<#
.SYNOPSIS (Top Shelf Hockey copy: never stops another Classic99)
  Load the cart in Classic99 for review and leave it running on its title screen.

.DESCRIPTION
  Leaves every other Classic99 running,
  starts the Downloads copy with the repo's classic99.ini, loads -Rom through
  the cartridge menu (tools/classic99-load.ps1), then presses SPACE and 2 to
  reach the cart.  Reports the ROM hash and the emulator's PID.

#>
param([Parameter(Mandatory=$true)][string]$Rom,
      [switch]$OnDefaultDesktop,[string]$ResultPath='')
$ErrorActionPreference = 'Stop'
$Rom = (Resolve-Path -LiteralPath $Rom).Path
$reviewRoot = Join-Path (Split-Path $PSScriptRoot -Parent) 'scratchpad/topshelf-review'
if (-not $OnDefaultDesktop) {
    New-Item -ItemType Directory -Force -Path $reviewRoot | Out-Null
    $result = Join-Path $reviewRoot 'launch-result.txt'
    Remove-Item -LiteralPath $result -ErrorAction SilentlyContinue
    Add-Type @"
using System;
using System.Text;
using System.Runtime.InteropServices;
public static class HockeyDesktop {
    [StructLayout(LayoutKind.Sequential, CharSet=CharSet.Unicode)]
    public struct STARTUPINFO {
        public int cb; public string lpReserved; public string lpDesktop; public string lpTitle;
        public int dwX,dwY,dwXSize,dwYSize,dwXCountChars,dwYCountChars,dwFillAttribute,dwFlags;
        public short wShowWindow,cbReserved2; public IntPtr lpReserved2,hStdInput,hStdOutput,hStdError;
    }
    [StructLayout(LayoutKind.Sequential)]
    public struct PROCESS_INFORMATION { public IntPtr hProcess,hThread; public int dwProcessId,dwThreadId; }
    [DllImport("kernel32.dll",CharSet=CharSet.Unicode,SetLastError=true)]
    public static extern bool CreateProcessW(string app,StringBuilder command,IntPtr processAttributes,
        IntPtr threadAttributes,bool inheritHandles,uint flags,IntPtr environment,string directory,
        ref STARTUPINFO startup,out PROCESS_INFORMATION process);
    [DllImport("kernel32.dll")] public static extern uint WaitForSingleObject(IntPtr handle,uint milliseconds);
    [DllImport("kernel32.dll")] public static extern bool GetExitCodeProcess(IntPtr handle,out uint code);
    [DllImport("kernel32.dll")] public static extern bool CloseHandle(IntPtr handle);
}
"@
    $powershell = Join-Path $PSHOME 'powershell.exe'
    $command = '"'+$powershell+'" -NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File "'+$PSCommandPath+'" -Rom "'+$Rom+'" -OnDefaultDesktop -ResultPath "'+$result+'"'
    $startup = New-Object HockeyDesktop+STARTUPINFO
    $startup.cb = [Runtime.InteropServices.Marshal]::SizeOf($startup)
    $startup.lpDesktop = 'WinSta0\Default'
    $startup.dwFlags = 1
    $startup.wShowWindow = 0
    $process = New-Object HockeyDesktop+PROCESS_INFORMATION
    $started = [HockeyDesktop]::CreateProcessW($powershell,[System.Text.StringBuilder]::new($command),
        [IntPtr]::Zero,[IntPtr]::Zero,$false,0x08000000,[IntPtr]::Zero,$PSScriptRoot,[ref]$startup,[ref]$process)
    if (-not $started) { throw "Default desktop launch failed: $([Runtime.InteropServices.Marshal]::GetLastWin32Error())" }
    try {
        if ([HockeyDesktop]::WaitForSingleObject($process.hProcess,60000) -ne 0) { throw 'Default desktop launcher timed out.' }
        $exitCode = 0
        [void][HockeyDesktop]::GetExitCodeProcess($process.hProcess,[ref]$exitCode)
        if ($exitCode -ne 0) { throw "Default desktop launcher failed: $(Get-Content -LiteralPath $result -Raw -ErrorAction SilentlyContinue)" }
    } finally {
        [void][HockeyDesktop]::CloseHandle($process.hThread)
        [void][HockeyDesktop]::CloseHandle($process.hProcess)
    }
    Get-Content -LiteralPath $result
    return
}
$repo = Split-Path (Split-Path (Split-Path $PSScriptRoot))   # AI-Games
Add-Type @"
using System;
using System.Runtime.InteropServices;
public class L99 {
    public delegate bool EnumProc(IntPtr h, IntPtr p);
    [DllImport("user32.dll")] public static extern bool EnumWindows(EnumProc cb, IntPtr p);
    [DllImport("user32.dll")] public static extern uint GetWindowThreadProcessId(IntPtr h, out uint pid);
    [DllImport("user32.dll")] public static extern bool IsWindowVisible(IntPtr h);
    [DllImport("user32.dll")] public static extern IntPtr GetMenu(IntPtr h);
    [DllImport("user32.dll")] public static extern bool SetForegroundWindow(IntPtr h);
    [DllImport("user32.dll")] public static extern IntPtr GetForegroundWindow();
    [DllImport("user32.dll")] public static extern bool ShowWindow(IntPtr h, int cmd);
    [DllImport("user32.dll")] public static extern void keybd_event(byte vk, byte scan, uint flags, IntPtr extra);
    [DllImport("user32.dll")] public static extern uint MapVirtualKey(uint code, uint type);
}
"@
Start-Sleep -Milliseconds 500
$emulator = Join-Path $env:USERPROFILE 'Downloads/classic99/classic99.exe'
$review = $reviewRoot             # keep this copy's review files inside its own directory
New-Item -ItemType Directory -Force (Join-Path $review 'DSK1') | Out-Null    # saved games
Copy-Item (Join-Path $repo 'classic99.ini') (Join-Path $review 'classic99.ini') -Force
$p = Start-Process -FilePath $emulator -WorkingDirectory $review -WindowStyle Normal -PassThru
[void]$p.WaitForInputIdle(3000)
& (Join-Path $repo 'tools/classic99-load.ps1') -ProcessId $p.Id -Rom $Rom -LoadTimeoutMs 3000

$script:win = [IntPtr]::Zero
$script:wantPid = $p.Id
$cb = [L99+EnumProc] {
    param($h, $x)
    $pid2 = 0
    [void][L99]::GetWindowThreadProcessId($h, [ref]$pid2)
    if ($pid2 -eq $script:wantPid -and [L99]::IsWindowVisible($h) -and [L99]::GetMenu($h) -ne [IntPtr]::Zero) { $script:win = $h }
    return $true
}
[void][L99]::EnumWindows($cb, [IntPtr]::Zero)
if ($script:win -eq [IntPtr]::Zero) { throw 'no visible Classic99 window' }
[void][L99]::ShowWindow($script:win, 9)
[L99]::keybd_event(0x12, 0, 0, [IntPtr]::Zero); [L99]::keybd_event(0x12, 0, 2, [IntPtr]::Zero)
[void][L99]::SetForegroundWindow($script:win)
Start-Sleep -Milliseconds 1500
foreach ($vk in 0x20, 0x32) {            # SPACE past the TI title, 2 = the cartridge
    $sc = [byte][L99]::MapVirtualKey($vk, 0)
    [L99]::keybd_event($vk, $sc, 0, [IntPtr]::Zero); Start-Sleep -Milliseconds 150
    [L99]::keybd_event($vk, $sc, 2, [IntPtr]::Zero); Start-Sleep -Milliseconds 1500
}
$hash = (Get-FileHash -LiteralPath $Rom -Algorithm SHA256).Hash
$capturePath = Join-Path (Split-Path $PSScriptRoot -Parent) 'artifacts/captures/review-title.png'
& (Join-Path $repo 'games/Choplifter/tools/capture.ps1') -ProcessId $p.Id -Out $capturePath -SettleMs 250 | Out-Null
$message = 'Classic99 PID {0} running {1} (SHA256 {2}); capture {3}' -f $p.Id, $Rom, $hash, $capturePath
if ($ResultPath) { Set-Content -LiteralPath $ResultPath -Value $message }
Write-Output $message

