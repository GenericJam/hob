# Fails unless Windows says the window HANDLE (0x...) is per-monitor DPI aware, version 2.
# Any other window is drawn at 100 % and stretched on a display of another scale.
param([Parameter(Mandatory)][string]$Handle)
$ErrorActionPreference = "Stop"

Add-Type -Namespace Hob -Name Dpi -MemberDefinition @"
[DllImport("user32.dll")] public static extern IntPtr GetWindowDpiAwarenessContext(IntPtr window);
[DllImport("user32.dll")] public static extern bool AreDpiAwarenessContextsEqual(IntPtr a, IntPtr b);
"@

$context = [Hob.Dpi]::GetWindowDpiAwarenessContext([IntPtr][Convert]::ToInt64($Handle, 16))
$names = [ordered]@{
  "unaware" = -1; "system aware" = -2; "per-monitor aware" = -3
  "per-monitor aware (V2)" = -4; "unaware (GDI scaled)" = -5
}
$is = $names.Keys | Where-Object { [Hob.Dpi]::AreDpiAwarenessContextsEqual($context, [IntPtr]$names[$_]) }
Write-Output "DPI awareness of window ${Handle}: $(if ($is) { $is } else { 'none: no such window' })"
if ($is -ne "per-monitor aware (V2)") { exit 1 }
