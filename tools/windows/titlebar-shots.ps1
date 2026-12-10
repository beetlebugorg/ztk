# Copyright (c) 2026 Jeremy Collins
# SPDX-License-Identifier: BSD-2-Clause
# Takes the pictures of the samples of the title bar on Windows: each
# script of examples/titlebar/ in light and dark, as the window that ztk
# shows with its frame, into docs/site/shots/windows-titlebar-NAME-SCHEME.png.
# PrintWindow captures the window, also under other windows, and the
# picture is cropped to the visible frame (DWMWA_EXTENDED_FRAME_BOUNDS).
# Set the scale of the display first (Settings, Display, Scale): the
# pictures of the docs are at 200%.
# Run: pwsh tools/windows/titlebar-shots.ps1 [NAME ...]
param([string[]]$Names = @('toolbar', 'tall'))
$root = Split-Path (Split-Path $PSScriptRoot)
$ztk = Join-Path $root 'zig-out\bin\ztk.exe'
$tmp = Join-Path $root 'zig-out\titlebar-shots'
New-Item -ItemType Directory -Force $tmp | Out-Null
Add-Type -AssemblyName System.Drawing
Add-Type @"
using System; using System.Runtime.InteropServices;
public static class TitlebarShot {
  [StructLayout(LayoutKind.Sequential)] public struct RECT { public int L, T, R, B; }
  [DllImport("user32.dll")] public static extern bool GetWindowRect(IntPtr h, out RECT r);
  [DllImport("user32.dll")] public static extern bool PrintWindow(IntPtr h, IntPtr dc, uint f);
  [DllImport("dwmapi.dll")] public static extern int DwmGetWindowAttribute(IntPtr h, int a, out RECT r, int n);
}
"@
foreach ($name in $Names) {
  foreach ($scheme in 'light', 'dark') {
    $script = (Join-Path $root "examples\titlebar\$name.tcl") -replace '\\', '/'
    $run = Join-Path $tmp "run-$name-$scheme.tcl"
    Set-Content -Path $run -Value "ztk::style scheme $scheme`nsource {$script}"
    $p = Start-Process -FilePath $ztk -ArgumentList $run -PassThru
    $hw = [IntPtr]::Zero
    for ($i = 0; $i -lt 40 -and $hw -eq [IntPtr]::Zero; $i++) { Start-Sleep -Milliseconds 250; $p.Refresh(); $hw = $p.MainWindowHandle }
    if ($hw -eq [IntPtr]::Zero) { Stop-Process -Id $p.Id -Force -ErrorAction SilentlyContinue; throw "no window of $run" }
    try {
      Start-Sleep -Seconds 2
      $r = New-Object TitlebarShot+RECT; [TitlebarShot]::GetWindowRect($hw, [ref]$r) | Out-Null
      $f = New-Object TitlebarShot+RECT; [TitlebarShot]::DwmGetWindowAttribute($hw, 9, [ref]$f, 16) | Out-Null
      $bmp = New-Object System.Drawing.Bitmap ($r.R - $r.L), ($r.B - $r.T)
      $g = [System.Drawing.Graphics]::FromImage($bmp); $dc = $g.GetHdc()
      [TitlebarShot]::PrintWindow($hw, $dc, 2) | Out-Null
      $g.ReleaseHdc($dc); $g.Dispose()
      $crop = New-Object System.Drawing.Rectangle ($f.L - $r.L), ($f.T - $r.T), ($f.R - $f.L), ($f.B - $f.T)
      $out = Join-Path $root "docs\site\shots\windows-titlebar-$name-$scheme.png"
      $c = $bmp.Clone($crop, $bmp.PixelFormat); $c.Save($out); $c.Dispose(); $bmp.Dispose()
      $out
    } finally { Stop-Process -Id $p.Id -Force -ErrorAction SilentlyContinue }
  }
}
