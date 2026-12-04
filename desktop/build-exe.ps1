# Builds "Loop Maker.exe" in the Music Maker folder.
# Uses the C# compiler built into Windows (.NET Framework 4.8) plus Microsoft's WebView2 SDK from NuGet
# (downloaded once into %LOCALAPPDATA%\LoopMaker-build). Run:  powershell -ExecutionPolicy Bypass -File build-exe.ps1
$ErrorActionPreference = 'Stop'
$here    = Split-Path -Parent $MyInvocation.MyCommand.Path
$project = Split-Path -Parent $here
$cache   = Join-Path $env:LOCALAPPDATA 'LoopMaker-build'
$sdkVer  = '1.0.4370.26'
$sdk     = Join-Path $cache "webview2-$sdkVer"
$csc     = Join-Path $env:WINDIR 'Microsoft.NET\Framework64\v4.0.30319\csc.exe'

# 1. WebView2 SDK
if (-not (Test-Path "$sdk\lib\net462\Microsoft.Web.WebView2.Core.dll")) {
  New-Item -ItemType Directory -Force $sdk | Out-Null
  $zip = Join-Path $cache "webview2-$sdkVer.zip"
  Write-Output "Downloading WebView2 SDK $sdkVer from nuget.org..."
  Invoke-WebRequest "https://api.nuget.org/v3-flatcontainer/microsoft.web.webview2/$sdkVer/microsoft.web.webview2.$sdkVer.nupkg" -OutFile $zip -UseBasicParsing
  Expand-Archive $zip $sdk -Force
}
$core    = "$sdk\lib\net462\Microsoft.Web.WebView2.Core.dll"
$winf    = "$sdk\lib\net462\Microsoft.Web.WebView2.WinForms.dll"
$loader  = "$sdk\runtimes\win-x64\native\WebView2Loader.dll"
foreach ($f in $core, $winf, $loader) {
  if ((Get-AuthenticodeSignature $f).Status -ne 'Valid') { throw "Signature check failed: $f" }
}

# 2. App icon (drawn here so the build has no other inputs)
Add-Type -AssemblyName System.Drawing
function New-IconPng([int]$size) {
  $bmp = New-Object System.Drawing.Bitmap $size, $size
  $g = [System.Drawing.Graphics]::FromImage($bmp)
  $g.SmoothingMode = 'AntiAlias'; $g.Clear([System.Drawing.Color]::Transparent)
  $s = $size / 256.0
  $path = New-Object System.Drawing.Drawing2D.GraphicsPath
  $r = 64 * $s; $w = $size - 1
  $path.AddArc(0, 0, $r, $r, 180, 90); $path.AddArc($w - $r, 0, $r, $r, 270, 90)
  $path.AddArc($w - $r, $w - $r, $r, $r, 0, 90); $path.AddArc(0, $w - $r, $r, $r, 90, 90); $path.CloseFigure()
  $g.FillPath((New-Object System.Drawing.SolidBrush ([System.Drawing.Color]::FromArgb(21, 25, 34))), $path)
  $green = New-Object System.Drawing.SolidBrush ([System.Drawing.Color]::FromArgb(53, 224, 161))
  $g.FillRectangle($green, 54 * $s, 126 * $s, 148 * $s, 64 * $s)
  $g.FillEllipse($green, 54 * $s, 166 * $s, 148 * $s, 48 * $s)
  $g.FillEllipse((New-Object System.Drawing.SolidBrush ([System.Drawing.Color]::FromArgb(232, 235, 242))), 54 * $s, 102 * $s, 148 * $s, 48 * $s)
  $pen = New-Object System.Drawing.Pen ([System.Drawing.Color]::FromArgb(255, 179, 71)), ([Math]::Max(2, 16 * $s))
  $pen.StartCap = 'Round'; $pen.EndCap = 'Round'
  $g.DrawLine($pen, 66 * $s, 36 * $s, 128 * $s, 118 * $s); $g.DrawLine($pen, 190 * $s, 36 * $s, 128 * $s, 118 * $s)
  $g.Dispose()
  $ms = New-Object System.IO.MemoryStream; $bmp.Save($ms, [System.Drawing.Imaging.ImageFormat]::Png); $bmp.Dispose()
  return , $ms.ToArray()
}
$sizes = 16, 32, 48, 256
$pngs = @(); foreach ($sz in $sizes) { $pngs += , (New-IconPng $sz) }
$ico = Join-Path $cache 'LoopMaker.ico'
$fs = [System.IO.File]::Create($ico); $bw = New-Object System.IO.BinaryWriter $fs
$bw.Write([UInt16]0); $bw.Write([UInt16]1); $bw.Write([UInt16]$sizes.Count)
$offset = 6 + 16 * $sizes.Count
for ($i = 0; $i -lt $sizes.Count; $i++) {
  $d = $sizes[$i] % 256
  $bw.Write([byte]$d); $bw.Write([byte]$d); $bw.Write([byte]0); $bw.Write([byte]0)
  $bw.Write([UInt16]1); $bw.Write([UInt16]32); $bw.Write([UInt32]$pngs[$i].Length); $bw.Write([UInt32]$offset)
  $offset += $pngs[$i].Length
}
foreach ($p in $pngs) { $bw.Write($p) }
$bw.Close()

# 3. Compile, embedding the web app and the WebView2 files
$stage = Join-Path $cache 'stage'
New-Item -ItemType Directory -Force $stage | Out-Null
Copy-Item (Join-Path $project 'DnB Loop Maker.html') (Join-Path $stage 'index.html') -Force
$kit = Join-Path $project 'salamander-kit.js'
if (-not (Test-Path $kit)) { throw "salamander-kit.js not found next to the app" }
$out = Join-Path $project 'Loop Maker.exe'
& $csc /nologo /target:winexe /platform:x64 /optimize+ "/out:$out" "/win32icon:$ico" `
  /r:System.Windows.Forms.dll /r:System.Drawing.dll "/r:$core" "/r:$winf" `
  "/resource:$stage\index.html,index.html" "/resource:$kit,salamander-kit.js" `
  "/resource:$core,Microsoft.Web.WebView2.Core.dll" "/resource:$winf,Microsoft.Web.WebView2.WinForms.dll" `
  "/resource:$loader,WebView2Loader.dll" (Join-Path $here 'LoopMaker.cs')
if ($LASTEXITCODE -ne 0) { throw "Compile failed" }
Write-Output ("Built {0} ({1:N1} MB)" -f $out, ((Get-Item $out).Length / 1MB))
