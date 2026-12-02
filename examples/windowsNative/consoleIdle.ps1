# Gate for a windowed run on d87's console: exits 0 only when the person has given no input for MinIdleMs on the
# unlocked default desktop. Run it in the console session (desk.sh run), never over ssh, which is session 0.
#   desk.sh run --job "<session>: <what>" --cwd <work dir> -- powershell -NoProfile -ExecutionPolicy Bypass -File examples\windowsNative\consoleIdle.ps1 ^&^& out\app.exe
param([uint32]$MinIdleMs = 300000)
$ErrorActionPreference = 'Stop'
Add-Type @'
using System;
using System.Text;
using System.Runtime.InteropServices;
public static class ConsoleIdle {
    [StructLayout(LayoutKind.Sequential)]
    struct LastInput { public uint size; public uint time; }
    [DllImport("user32.dll")]
    static extern bool GetLastInputInfo(ref LastInput input);
    [DllImport("kernel32.dll")]
    static extern uint GetTickCount();
    [DllImport("user32.dll", SetLastError=true)]
    static extern IntPtr OpenInputDesktop(uint flags, bool inherit, uint access);
    [DllImport("user32.dll")]
    static extern bool CloseDesktop(IntPtr desktop);
    [DllImport("user32.dll", CharSet=CharSet.Unicode, SetLastError=true)]
    static extern bool GetUserObjectInformation(IntPtr obj, int index, StringBuilder value, uint length, out uint needed);
    public static string InputDesktop() {
        IntPtr desktop = OpenInputDesktop(0, false, 1);
        if (desktop == IntPtr.Zero) return "unavailable-error-" + Marshal.GetLastWin32Error();
        try {
            var value = new StringBuilder(256);
            uint needed;
            if (!GetUserObjectInformation(desktop, 2, value, 512, out needed)) return "unavailable-error-" + Marshal.GetLastWin32Error();
            return value.ToString();
        } finally { CloseDesktop(desktop); }
    }
    public static uint IdleMs() {
        var input = new LastInput { size = 8 };
        if (!GetLastInputInfo(ref input)) throw new Exception("GetLastInputInfo failed");
        return unchecked(GetTickCount() - input.time);
    }
}
'@
$idle = [ConsoleIdle]::IdleMs()
$desktop = [ConsoleIdle]::InputDesktop()
Write-Output "console idle-ms=$idle input-desktop=$desktop"
if ($idle -lt $MinIdleMs -or $desktop -ne 'Default' -or @(Get-Process -Name LogonUI -ErrorAction SilentlyContinue).Count -gt 0) {
    Write-Output 'console in use or locked: not running the windowed job'
    exit 77
}
exit 0
