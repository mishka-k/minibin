# Dump taskbar UIA buttons (name + help text) to a UTF-8 file for inspection.
param([string]$Out = "$env:TEMP\tray_uia.txt")
Add-Type -AssemblyName UIAutomationClient
Add-Type -AssemblyName UIAutomationTypes
$AE = [System.Windows.Automation.AutomationElement]
$TS = [System.Windows.Automation.TreeScope]
$root = $AE::RootElement
$trayCond = New-Object System.Windows.Automation.PropertyCondition($AE::ClassNameProperty, 'Shell_TrayWnd')
$tray = $root.FindFirst($TS::Children, $trayCond)
$lines = New-Object System.Collections.Generic.List[string]
if ($null -eq $tray) {
  $lines.Add('NO TRAY WINDOW')
} else {
  $all = $tray.FindAll($TS::Descendants, [System.Windows.Automation.Condition]::TrueCondition)
  $lines.Add("descendants: $($all.Count)")
  foreach ($e in $all) {
    $c = $e.Current
    $n = $c.Name; $h = $c.HelpText
    if ($n -or $h) {
      $r = $c.BoundingRectangle
      $lines.Add(("{0} | name='{1}' | help='{2}' | cls='{3}' | rect={4},{5},{6},{7}" -f $c.ControlType.ProgrammaticName, $n, $h, $c.ClassName, [int]$r.X, [int]$r.Y, [int]$r.Width, [int]$r.Height))
    }
  }
}
[System.IO.File]::WriteAllLines($Out, $lines, (New-Object System.Text.UTF8Encoding($false)))
Write-Output "wrote $($lines.Count) lines to $Out"
