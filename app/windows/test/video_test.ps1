# Makes videos as phones film them, has video.cpp shrink and cut them, and looks
# at what comes out.
$ErrorActionPreference = 'Stop'
$here = $PSScriptRoot
$out = Join-Path ([IO.Path]::GetTempPath()) 'video-test'
New-Item -ItemType Directory -Force $out | Out-Null
Set-Location $out
if (-not (Get-Command ffmpeg -ErrorAction SilentlyContinue)) {
  choco install ffmpeg --no-progress -y | Out-Null
  $env:Path += ";$env:ProgramData\chocolatey\bin"
}
$vs = & "${env:ProgramFiles(x86)}\Microsoft Visual Studio\Installer\vswhere.exe" -latest -property installationPath
cmd /c "`"$vs\VC\Auxiliary\Build\vcvars64.bat`" >nul && cl /nologo /std:c++20 /W4 /WX /EHsc /DUNICODE /D_UNICODE /DNOMINMAX `"$here\video_test.cpp`" `"$here\..\runner\video.cpp`" windowsapp.lib user32.lib /Fe:video_test.exe"
if ($LASTEXITCODE -ne 0) { throw 'It does not compile' }

$film = '-hide_banner', '-loglevel', 'error', '-y', '-f', 'lavfi', '-i', 'testsrc2=size=1920x1080:rate=30:duration=6', '-f', 'lavfi', '-i', 'sine=frequency=440:duration=6', '-shortest', '-pix_fmt', 'yuv420p', '-b:v', '12M', '-metadata', 'location=+48.8584+002.2945/'
ffmpeg @film -c:v libx264 -c:a aac wide.mp4
# Held upright: filmed lying, with a note how to turn it.
ffmpeg -hide_banner -loglevel error -y -display_rotation 90 -i wide.mp4 -c copy upright.mp4
ffmpeg -hide_banner -loglevel error -y -i wide.mp4 -an -c copy silent.mov
# As iPhones write it.
ffmpeg -hide_banner -loglevel error -y -i wide.mp4 -c copy -movflags use_metadata_tags -metadata com.apple.quicktime.location.ISO6709=+48.8584+002.2945/ apple.mov
ffmpeg -hide_banner -loglevel error -y -i wide.mp4 -vf scale=640:360 -c:a copy small.mp4
Set-Content broken.mp4 'not a video'

function Look($file) {
  $about = ffprobe -v error -print_format json -show_streams -show_format $file | ConvertFrom-Json
  $video = $about.streams | Where-Object codec_type -eq 'video'
  $turn = ($video.side_data_list | Where-Object rotation | Select-Object -First 1).rotation
  $size = if ($turn -and [Math]::Abs($turn) % 180 -eq 90) { "$($video.height)x$($video.width)" } else { "$($video.width)x$($video.height)" }
  $sound = if ($about.streams | Where-Object codec_type -eq 'audio') { 'sound' } else { 'silent' }
  $place = if ("$($about.format.tags) $($video.tags)" -match '48\.8' -or [Text.Encoding]::Latin1.GetString([IO.File]::ReadAllBytes("$out\$file")) -match '48\.8') { ', and where it was taken' }
  "$($video.codec_name) $size $sound $([Math]::Round([double]$about.format.duration)) s$place"
}
foreach ($f in 'wide.mp4', 'silent.mov', 'apple.mov') { if ((Look $f) -notmatch 'where it was taken') { throw "$f has no place" } }
$bad = 0
function Try-It($expected, $from, $to, $more = @()) {
  $clock = [Diagnostics.Stopwatch]::StartNew()
  $did = Start-Process .\video_test.exe -ArgumentList (@("$out\$from", "$out\$to") + $more) -Wait -PassThru -NoNewWindow
  $is = if ($did.ExitCode -eq 0) { Look $to } else { "ended with $($did.ExitCode)" }
  Write-Host "$to`: $is, $((Get-Item $to -ErrorAction SilentlyContinue).Length) bytes, $($clock.Elapsed.TotalSeconds) s"
  if ($is -ne $expected) { Write-Host "  expected: $expected"; $script:bad++ }
}
Try-It 'h264 1280x720 sound 6 s' wide.mp4 a.mp4
Try-It 'h264 720x1280 sound 6 s' upright.mp4 b.mp4
Try-It 'h264 1280x720 silent 6 s' silent.mov c.mp4
Try-It 'h264 640x360 sound 6 s' small.mp4 d.mp4
Try-It 'h264 1280x720 sound 3 s' wide.mp4 e.mp4 @('1000', '4000')
Try-It 'h264 1280x720 silent 3 s' wide.mp4 f.mp4 @('1000', '4000', 'mute')
Try-It 'h264 1280x720 sound 6 s' apple.mov h.mp4
Try-It 'ended with 1' broken.mp4 g.mp4
# Pictures from it (Windows makes the sides even), in a format that Flutter reads, and the right way up.
foreach ($film in @(@('wide.mp4', '240x136'), @('upright.mp4', '136x240'))) {
  $did = Start-Process .\video_test.exe -ArgumentList @('frames', "$out\$($film[0])", "$out\frame") -Wait -PassThru -NoNewWindow
  $about = ffprobe -v error -print_format json -show_streams "$out\frame9" | ConvertFrom-Json
  $is = "$($about.streams[0].width)x$($about.streams[0].height)"
  Write-Host "Frames of $($film[0]): ended with $($did.ExitCode), $($about.streams[0].codec_name) $is"
  if ($did.ExitCode -ne 0 -or $is -ne $film[1] -or $about.streams[0].codec_name -notin 'png', 'mjpeg', 'bmp') { Write-Host "  expected: $($film[1])"; $bad++ }
}
# The right way up: the top of the picture is light blue.
ffmpeg -hide_banner -loglevel error -y -i b.mp4 -frames:v 1 -vf 'crop=8:8:16:16,scale=1:1' -pix_fmt rgb24 -f rawvideo top.rgb
$top = [IO.File]::ReadAllBytes("$out\top.rgb")
if ($top[0] -gt 60 -or $top[1] -lt 190 -or $top[2] -lt 190) { Write-Host "The upright one is turned: $top"; $bad++ }
if ($bad) { throw "$bad are not as expected" }
