# Check whether the desktop "Recycle Bin" icon item is visible in the desktop UIA tree.
param([string]$Out = "$env:TEMP\desktop_items.txt")
Add-Type -AssemblyName UIAutomationClient
Add-Type -AssemblyName UIAutomationTypes
$AE = [System.Windows.Automation.AutomationElement]
$TS = [System.Windows.Automation.TreeScope]
$root = $AE::RootElement
$defView = $root.FindFirst($TS::Children, (New-Object System.Windows.Automation.PropertyCondition($AE::ClassNameProperty, 'Progman')))
$lines = New-Object System.Collections.Generic.List[string]
$found = $false
if ($defView -ne $null) {
  $all = $defView.FindAll($TS::Descendants, [System.Windows.Automation.Condition]::TrueCondition)
  $lines.Add("progman descendants: $($all.Count)")
  foreach ($e in $all) {
    $c = $e.Current
    if ($c.ControlType.ProgrammaticName -eq 'ControlType.ListItem') {
      $r = $c.BoundingRectangle
      $lines.Add(("LISTITEM name='{0}' cls='{1}' rect={2},{3},{4},{5}" -f $c.Name, $c.ClassName, [int]$r.X, [int]$r.Y, [int]$r.Width, [int]$r.Height))
      if ($c.Name -match 'Корзина|Recycle') { $found = $true }
    }
  }
} else { $lines.Add('NO PROGMAN') }
$lines.Add("RECYCLE_BIN_ITEM_PRESENT=$found")
[System.IO.File]::WriteAllLines($Out, $lines, (New-Object System.Text.UTF8Encoding($false)))
Write-Output "wrote $Out ($($lines.Count) lines)"
