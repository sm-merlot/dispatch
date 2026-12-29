# Has cutout.cpp cut a drawn ball off its background, with the model that the app
# downloads (lib/stickers/cut.dart), and looks at the answer.
$ErrorActionPreference = 'Stop'
$here = $PSScriptRoot
$out = Join-Path ([IO.Path]::GetTempPath()) 'cutout-test'
New-Item -ItemType Directory -Force $out | Out-Null
Set-Location $out
$source = Get-Content -Raw "$here\..\..\lib\stickers\model.dart"
$from = [regex]::Match($source, "https://github\.com/[^']+\.onnx").Value
$sum = [regex]::Match($source, "'([0-9a-f]{64})'").Groups[1].Value
Invoke-WebRequest $from -OutFile model.onnx
if ((Get-FileHash model.onnx).Hash -ne $sum) { throw 'Another file than the app expects' }
$vs = & "${env:ProgramFiles(x86)}\Microsoft Visual Studio\Installer\vswhere.exe" -latest -property installationPath
cmd /c "`"$vs\VC\Auxiliary\Build\vcvars64.bat`" >nul && cl /nologo /O2 /std:c++20 /W4 /WX /EHsc /DUNICODE /D_UNICODE /DNOMINMAX `"$here\cutout_test.cpp`" `"$here\..\runner\cutout.cpp`" windowsapp.lib user32.lib /Fe:cutout_test.exe"
if ($LASTEXITCODE -ne 0) { throw 'It does not compile' }

Add-Type -AssemblyName System.Drawing
$side = 1024
function Pixels([System.Drawing.Bitmap]$picture) {
  $all = New-Object System.Drawing.Rectangle 0, 0, $side, $side
  $data = $picture.LockBits($all, 'ReadOnly', [System.Drawing.Imaging.PixelFormat]::Format32bppArgb)
  $bytes = New-Object byte[] ($side * $side * 4)
  [Runtime.InteropServices.Marshal]::Copy($data.Scan0, $bytes, 0, $bytes.Length)
  $picture.UnlockBits($data)
  $bytes # blue, green, red
}
$picture = New-Object System.Drawing.Bitmap $side, $side
$g = [System.Drawing.Graphics]::FromImage($picture)
$g.Clear([System.Drawing.Color]::FromArgb(255, 170, 200, 170))
$ball = New-Object System.Drawing.Rectangle 262, 262, 500, 500
$paint = New-Object System.Drawing.Drawing2D.LinearGradientBrush $ball, ([System.Drawing.Color]::FromArgb(255, 60, 40)), ([System.Drawing.Color]::FromArgb(110, 0, 10)), 60
$g.FillEllipse($paint, $ball)
$g.Dispose()
$bytes = Pixels $picture
for ($i = 0; $i -lt $bytes.Length; $i += 4) { $bytes[$i], $bytes[$i + 2] = $bytes[$i + 2], $bytes[$i] }
[IO.File]::WriteAllBytes("$out\ball.rgba", $bytes)

$clock = [Diagnostics.Stopwatch]::StartNew()
.\cutout_test.exe model.onnx ball.rgba ball.mask
if ($LASTEXITCODE -ne 0) { throw "It ended with $LASTEXITCODE" }
Write-Host "$($clock.Elapsed.TotalSeconds) s"
$mask = [IO.File]::ReadAllBytes("$out\ball.mask")
$at = { param($x, $y) $mask[$y * $side + $x] }
$in = & $at 512 512; $edge = & $at 512 290; $corner = & $at 60 60; $beside = & $at 200 512
Write-Host "Middle $in, just inside $edge, beside $beside, corner $corner"
if ($in -lt 200 -or $edge -lt 200 -or $corner -gt 50 -or $beside -gt 50) { throw 'It cut out something else' }
$broken = Start-Process .\cutout_test.exe -ArgumentList 'cutout_test.exe', 'ball.rgba', 'none' -Wait -PassThru -NoNewWindow
if ($broken.ExitCode -ne 1) { throw "With a broken model it ended with $($broken.ExitCode)" }
