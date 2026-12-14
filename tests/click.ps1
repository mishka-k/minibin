# Physical-pixel mouse helper: -X/-Y are physical screen pixels; -Action move|click|rclick|hover
param([int]$X, [int]$Y, [string]$Action = 'move', [int]$Dwell = 150)
Add-Type -TypeDefinition @'
using System;
using System.Runtime.InteropServices;
public class PhysMouse {
  [DllImport("user32.dll")] public static extern bool SetProcessDPIAware();
  [DllImport("user32.dll")] public static extern bool SetCursorPos(int x, int y);
  [DllImport("user32.dll")] public static extern void mouse_event(uint f, uint dx, uint dy, uint d, UIntPtr e);
}
'@
[PhysMouse]::SetProcessDPIAware() | Out-Null
# approach from a nearby point so hover/move events are generated
[PhysMouse]::SetCursorPos($X - 20, $Y - 12) | Out-Null
Start-Sleep -Milliseconds 80
[PhysMouse]::SetCursorPos($X, $Y) | Out-Null
Start-Sleep -Milliseconds $Dwell
if ($Action -eq 'click') {
  [PhysMouse]::mouse_event(2, 0, 0, 0, [UIntPtr]::Zero)
  Start-Sleep -Milliseconds 60
  [PhysMouse]::mouse_event(4, 0, 0, 0, [UIntPtr]::Zero)
} elseif ($Action -eq 'rclick') {
  [PhysMouse]::mouse_event(8, 0, 0, 0, [UIntPtr]::Zero)
  Start-Sleep -Milliseconds 60
  [PhysMouse]::mouse_event(16, 0, 0, 0, [UIntPtr]::Zero)
}
Start-Sleep -Milliseconds 150
Write-Output "$Action at $X,$Y done"
