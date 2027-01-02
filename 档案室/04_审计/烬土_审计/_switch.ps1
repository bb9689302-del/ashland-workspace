Add-Type -AssemblyName UIAutomationClient,UIAutomationTypes
$win = [System.Windows.Automation.AutomationElement]::FromHandle([IntPtr]66914)
$all = $win.FindAll([System.Windows.Automation.TreeScope]::Descendants, [System.Windows.Automation.Condition]::TrueCondition)
$t = $null
foreach ($e in $all) { try { if ($e.Current.Name -match '^GLM\(玩法设计\)') { $t = $e; break } } catch {} }
if ($t) { $ip=$null; if ($t.TryGetCurrentPattern([System.Windows.Automation.InvokePattern]::Pattern,[ref]$ip)) { $ip.Invoke() } }
Start-Sleep -Seconds 2
$w2 = [System.Windows.Automation.AutomationElement]::FromHandle([IntPtr]66914)
"switched_to=" + $w2.Current.Name
