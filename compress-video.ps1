[CmdletBinding(PositionalBinding = $false)]
param(
  [Parameter(ValueFromRemainingArguments = $true)][string[]]$Path,
  [ValidateRange(1, 100)][double]$TargetMean = 97,
  [ValidateRange(1, 100)][double]$TargetLow = 94,
  [ValidateRange(0, 13)][int]$Preset = 5,
  [ValidateRange(0.1, 100)][double]$MaxSizeGB = 2
)
$ErrorActionPreference = 'Stop'
$env:SVT_LOG = '1'
$SampleSec = 6
$MaxSamples = 6
$Extensions = '.mp4', '.mov', '.m4v', '.mkv', '.avi', '.webm', '.wmv', '.mts', '.m2ts', '.ts', '.mpg', '.mpeg'
$Mp4Audio = 'aac', 'mp3', 'ac3', 'eac3', 'alac', 'opus', 'flac'
$Tools = @{}

function Find-Tool([string]$Name) {
  $command = Get-Command $Name -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
  if ($command) { return $command.Source }
  if (-not $env:LOCALAPPDATA) { return }
  $link = Join-Path $env:LOCALAPPDATA "Microsoft\WinGet\Links\$Name.exe"
  if (Test-Path -LiteralPath $link) { return $link }
  $packages = Join-Path $env:LOCALAPPDATA 'Microsoft\WinGet\Packages'
  if (Test-Path -LiteralPath $packages) {
    $file = Get-ChildItem -LiteralPath $packages -Directory -Filter 'Gyan.FFmpeg*' |
      Get-ChildItem -Recurse -Filter "$Name.exe" | Select-Object -First 1
    if ($file) { return $file.FullName }
  }
}

function Initialize-Tools {
  $Tools.ffmpeg = Find-Tool 'ffmpeg'
  $Tools.ffprobe = Find-Tool 'ffprobe'
  if (-not $Tools.ffmpeg -or -not $Tools.ffprobe) {
    Write-Host 'FFmpeg (free) is needed and is not installed.'
    if (-not (Get-Command winget -ErrorAction SilentlyContinue)) {
      throw 'winget is not available. Install the full FFmpeg build from https://www.gyan.dev/ffmpeg/builds/ and add it to PATH.'
    }
    if ((Read-Host 'Install it now with winget? (y/n)') -ne 'y') { throw 'FFmpeg is not installed.' }
    winget install --id Gyan.FFmpeg -e --source winget | Out-Host
    $Tools.ffmpeg = Find-Tool 'ffmpeg'
    $Tools.ffprobe = Find-Tool 'ffprobe'
    if (-not $Tools.ffmpeg -or -not $Tools.ffprobe) { throw 'FFmpeg was not found. Close this window and run again.' }
  }
  $encoders = (& $Tools.ffmpeg -hide_banner -encoders) -join "`n"
  $filters = (& $Tools.ffmpeg -hide_banner -filters) -join "`n"
  if ($encoders -notmatch 'libsvtav1' -or $filters -notmatch 'libvmaf') {
    throw 'This FFmpeg build lacks SVT-AV1 or VMAF. Install the full build: winget install --id Gyan.FFmpeg -e'
  }
}

function Invoke-FFmpeg([string[]]$Arguments) {
  & $Tools.ffmpeg @Arguments
  if ($LASTEXITCODE -ne 0) { throw "FFmpeg failed (code $LASTEXITCODE)" }
}

function Get-StreamValue([string]$File, [string]$Stream, [string]$Entry) {
  & $Tools.ffprobe -v error -select_streams $Stream -show_entries "stream=$Entry" -of default=nw=1:nk=1 $File |
    Select-Object -First 1
}

function Get-Duration([string]$File) {
  $value = & $Tools.ffprobe -v error -show_entries format=duration -of default=nw=1:nk=1 $File | Select-Object -First 1
  $seconds = 0.0
  $style = [Globalization.NumberStyles]::Float
  if (-not [double]::TryParse($value, $style, [Globalization.CultureInfo]::InvariantCulture, [ref]$seconds) -or $seconds -le 0) {
    throw 'The video length could not be read.'
  }
  $seconds
}

function Get-AudioHash([string]$File) {
  $hash = & $Tools.ffmpeg -v error -i $File -map 0:a -c copy -f md5 -
  if ($LASTEXITCODE -ne 0 -or -not $hash) { throw 'The sound could not be checked.' }
  $hash
}

function Select-Videos {
  Add-Type -AssemblyName System.Windows.Forms
  $dialog = New-Object System.Windows.Forms.OpenFileDialog
  $dialog.Title = 'Choose the videos to compress'
  $dialog.Multiselect = $true
  $dialog.Filter = 'Videos|' + (($Extensions | ForEach-Object { "*$_" }) -join ';') + '|All files|*.*'
  if ($dialog.ShowDialog() -eq [System.Windows.Forms.DialogResult]::OK) { $dialog.FileNames }
}

function Compress-Video([string]$File) {
  if (-not (Test-Path -LiteralPath $File -PathType Leaf)) { throw "File not found: $File" }
  $item = Get-Item -LiteralPath $File
  $src = $item.FullName
  $size = $item.Length
  if ($size -gt $MaxSizeGB * 1GB) { throw "This file is over the $MaxSizeGB GB limit." }

  $width = [int](Get-StreamValue $src 'v:0' 'width')
  $height = [int](Get-StreamValue $src 'v:0' 'height')
  if (-not $width -or -not $height) { throw 'No video was found in this file.' }
  $duration = Get-Duration $src
  $codec = Get-StreamValue $src 'v:0' 'codec_name'
  $audioCodecs = @(& $Tools.ffprobe -v error -select_streams a -show_entries stream=codec_name -of default=nw=1:nk=1 $src)
  $useMkv = @($audioCodecs | Where-Object { $_ -and $Mp4Audio -notcontains $_ }).Count -gt 0
  $ext = if ($useMkv) { '.mkv' } else { '.mp4' }
  $out = Join-Path $item.DirectoryName ($item.BaseName + '_compressed' + $ext)
  $part = Join-Path $item.DirectoryName ($item.BaseName + '_unfinished' + $ext)
  if (Test-Path -LiteralPath $out) { throw "The output already exists. Move or rename it first: $out" }
  if (Test-Path -LiteralPath $part) { throw "An unfinished file is in the way. Delete it first: $part" }
  Write-Host ('Source: {0}x{1} {2}, {3:N1} minutes, {4:N0} MB' -f $width, $height, $codec, ($duration / 60), ($size / 1e6))

  $tmp = Join-Path ([IO.Path]::GetTempPath()) ('compress_video_' + [guid]::NewGuid().ToString('N'))
  New-Item -ItemType Directory -Path $tmp | Out-Null
  Push-Location -LiteralPath $tmp
  try {
    $count = [int][Math]::Min($MaxSamples, [Math]::Max(1, [Math]::Floor($duration / $SampleSec)))
    Write-Host "Step 1 of 3: taking $count short samples"
    for ($i = 0; $i -lt $count; $i++) {
      $start = [int][Math]::Max(0, [Math]::Floor(($duration - $SampleSec) * ($i + 0.5) / $count))
      Invoke-FFmpeg @('-v', 'error', '-y', '-ss', "$start", '-i', $src, '-t', "$SampleSec", '-map', '0:v:0', '-an', '-fps_mode', 'passthrough', '-c:v', 'ffv1', "ref$i.mkv")
    }

    $model = if ([Math]::Max($width, $height) -gt 2600) { 'version=vmaf_4k_v0.6.1' } else { 'version=vmaf_v0.6.1' }
    $threads = [Environment]::ProcessorCount
    $sampled = [Math]::Min($duration, $count * $SampleSec)
    $crfs = 16, 18, 20, 22, 24, 26, 28, 30, 32, 34, 36, 38
    $lo = 0
    $hi = $crfs.Count - 1
    $best = $null
    Write-Host 'Step 2 of 3: finding the smallest setting that keeps the picture quality'
    while ($lo -le $hi) {
      $mid = [int][Math]::Floor(($lo + $hi) / 2)
      $crf = $crfs[$mid]
      $scores = @()
      $bytes = 0
      $watch = New-Object Diagnostics.Stopwatch
      for ($i = 0; $i -lt $count; $i++) {
        $watch.Start()
        Invoke-FFmpeg @('-v', 'error', '-y', '-i', "ref$i.mkv", '-fps_mode', 'passthrough', '-pix_fmt', 'yuv420p10le', '-c:v', 'libsvtav1', '-preset', "$Preset", '-crf', "$crf", '-svtav1-params', 'tune=0', "test$i.mkv")
        $watch.Stop()
        $bytes += (Get-Item "test$i.mkv").Length
        $sync = 'settb=AVTB,setpts=N/30/TB,format=yuv420p10le'
        $graph = "[0:v]$sync[d];[1:v]$sync[r];[d][r]libvmaf=model=${model}:n_threads=${threads}:log_fmt=json:log_path=vmaf.json"
        Invoke-FFmpeg @('-v', 'fatal', '-i', "test$i.mkv", '-i', "ref$i.mkv", '-lavfi', $graph, '-fps_mode', 'passthrough', '-f', 'null', '-')
        $scores += (Get-Content -Raw 'vmaf.json' | ConvertFrom-Json).frames | ForEach-Object { [double]$_.metrics.vmaf }
      }
      $mean = ($scores | Measure-Object -Average).Average
      $low = @($scores | Sort-Object)[[int][Math]::Floor($scores.Count * 0.05)]
      $estimate = $bytes / $sampled * $duration
      $pass = $mean -ge $TargetMean -and $low -ge $TargetLow
      $verdict = if ($pass) { 'pass' } else { 'too low' }
      Write-Host ('  CRF {0}: quality {1:N1}, worst frames {2:N1}, about {3:N0} MB, {4}' -f $crf, $mean, $low, ($estimate / 1e6), $verdict)
      if ($pass) {
        $best = @{ Crf = $crf; Bytes = $estimate; Seconds = $watch.Elapsed.TotalSeconds / $sampled * $duration }
        $lo = $mid + 1
      } else {
        $hi = $mid - 1
      }
    }
    if (-not $best) { throw 'No setting kept the quality high enough, so nothing was made.' }

    $audioBytes = 0
    foreach ($rate in @(& $Tools.ffprobe -v error -select_streams a -show_entries stream=bit_rate -of default=nw=1:nk=1 $src)) {
      if ($rate -match '^\d+$') { $audioBytes += [double]$rate / 8 * $duration }
    }
    $expected = $best.Bytes + $audioBytes
    Write-Host ('Chosen: CRF {0}. Expected size about {1:N0} MB (was {2:N0} MB).' -f $best.Crf, ($expected / 1e6), ($size / 1e6))
    if ($expected -gt 0.9 * $size) { throw 'This video is already well compressed. Shrinking it further would cost quality, so nothing was made.' }

    Write-Host ('Step 3 of 3: compressing the full video, roughly {0:N0} minutes. Keep this window open.' -f [Math]::Max(1, $best.Seconds / 60))
    $arguments = @('-v', 'error', '-stats', '-y', '-i', $src, '-map', '0:v:0', '-map', '0:a?', '-map_metadata', '0', '-map_chapters', '0', '-fps_mode', 'passthrough', '-pix_fmt', 'yuv420p10le', '-c:v', 'libsvtav1', '-preset', "$Preset", '-crf', "$($best.Crf)", '-svtav1-params', 'tune=0', '-c:a', 'copy')
    if (-not $useMkv) { $arguments += '-movflags', '+faststart' }
    Invoke-FFmpeg ($arguments + $part)

    Write-Host 'Checking the result'
    if ([Math]::Abs((Get-Duration $part) - $duration) -gt 1) { throw 'The length does not match the original, so the new file was removed.' }
    if ($audioCodecs.Count -gt 0) {
      if ((Get-AudioHash $src) -ne (Get-AudioHash $part)) { throw 'The sound does not match the original, so the new file was removed.' }
      Write-Host 'Sound: identical to the original'
    }
    $new = (Get-Item -LiteralPath $part).Length
    if ($new -ge $size) { throw 'The result was not smaller, so it was removed.' }
    Move-Item -LiteralPath $part -Destination $out
    Write-Host ('DONE: {0:N1} MB -> {1:N1} MB ({2:N0}% smaller)' -f ($size / 1e6), ($new / 1e6), (100 * (1 - $new / $size))) -ForegroundColor Green
    Write-Host $out
  } finally {
    Pop-Location
    if (Test-Path -LiteralPath $part) { Remove-Item -LiteralPath $part -Force }
    Remove-Item -LiteralPath $tmp -Recurse -Force
  }
}

$failed = 0
try {
  if (-not $Path) { $Path = @(Select-Videos) }
  if (-not $Path) { throw 'No video was chosen.' }
  Initialize-Tools
  try {
    Add-Type -Namespace CompressVideo -Name Power -MemberDefinition '[DllImport("kernel32.dll")] public static extern uint SetThreadExecutionState(uint flags);'
    [void][CompressVideo.Power]::SetThreadExecutionState([uint32]2147483649)
  } catch {
    Write-Host 'Windows may go to sleep during long videos.'
  }
  foreach ($file in $Path) {
    Write-Host "`n$file" -ForegroundColor Cyan
    try {
      Compress-Video $file
    } catch {
      $failed++
      Write-Host "STOPPED: $($_.Exception.Message)" -ForegroundColor Yellow
    }
  }
} catch {
  $failed++
  Write-Host "STOPPED: $($_.Exception.Message)" -ForegroundColor Yellow
}
exit $failed
