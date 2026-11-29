Add-Type -AssemblyName System.Windows.Forms
Add-Type -TypeDefinition @"
using System;
using System.Runtime.InteropServices;
public static class RemoteMonitorInput {
  [DllImport("user32.dll")] public static extern bool SetCursorPos(int X, int Y);
  [DllImport("user32.dll")] public static extern void mouse_event(uint flags, uint dx, uint dy, uint data, UIntPtr extraInfo);
  [DllImport("user32.dll")] public static extern void keybd_event(byte key, byte scan, uint flags, UIntPtr extraInfo);
}
"@

$keyMap = @{
  Enter=13; Escape=27; Backspace=8; Tab=9; Space=32; ArrowLeft=37; ArrowUp=38; ArrowRight=39; ArrowDown=40
  ShiftLeft=160; ShiftRight=161; ControlLeft=162; ControlRight=163; AltLeft=164; AltRight=165
  Delete=46; Home=36; End=35; PageUp=33; PageDown=34
}
foreach ($n in 1..12) { $keyMap["F$n"] = 111 + $n }

while ($null -ne ($line = [Console]::ReadLine())) {
  try {
    $m = $line | ConvertFrom-Json
    switch ($m.action) {
      'pointer' {
        $bounds = [System.Windows.Forms.Screen]::PrimaryScreen.Bounds
        $x = [int]([Math]::Max(0, [Math]::Min(1, [double]$m.x)) * ($bounds.Width - 1)) + $bounds.Left
        $y = [int]([Math]::Max(0, [Math]::Min(1, [double]$m.y)) * ($bounds.Height - 1)) + $bounds.Top
        [RemoteMonitorInput]::SetCursorPos($x, $y) | Out-Null
        if ($m.phase -eq 'down' -or $m.phase -eq 'up') {
          $flag = if ($m.button -eq 'right') { if ($m.phase -eq 'down') { 0x0008 } else { 0x0010 } } else { if ($m.phase -eq 'down') { 0x0002 } else { 0x0004 } }
          [RemoteMonitorInput]::mouse_event([uint32]$flag, 0, 0, 0, [UIntPtr]::Zero)
        }
      }
      'wheel' {
        $amount = [int]([Math]::Sign([double]$m.delta) * 120)
        [RemoteMonitorInput]::mouse_event(0x0800, 0, 0, [uint32]($amount -band 0xffffffffL), [UIntPtr]::Zero)
      }
      'key' {
        $code = [string]$m.code
        if ($code -match '^Key([A-Z])$') { $vk = [int][char]$Matches[1] }
        elseif ($code -match '^Digit([0-9])$') { $vk = [int][char]$Matches[1] }
        elseif ($code -match '^F([1-9]|1[0-2])$') { $vk = 111 + [int]$Matches[1] }
        elseif ($keyMap.ContainsKey($code)) { $vk = $keyMap[$code] }
        else { continue }
        $flags = if ($m.phase -eq 'up') { 0x0002 } else { 0 }
        [RemoteMonitorInput]::keybd_event([byte]$vk, 0, [uint32]$flags, [UIntPtr]::Zero)
      }
      'text' {
        Add-Type -AssemblyName System.Windows.Forms
        $escaped = [string]$m.text
        $escaped = $escaped.Replace('{', '{{').Replace('}', '}}').Replace('+', '{+}').Replace('^', '{^}').Replace('%', '{%}').Replace('~', '{~}').Replace('(', '{(}').Replace(')', '{)}')
        [System.Windows.Forms.SendKeys]::SendWait($escaped)
      }
    }
  } catch {
    [Console]::Error.WriteLine($_.Exception.Message)
  }
}
