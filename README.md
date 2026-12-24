# Compress Video

Make big videos much smaller on Windows, with a picture that is hard to tell from the original and sound that is bit-for-bit identical.

Real example: a 15-minute film festival talk went from **1,193 MB to 210 MB (82% smaller)**.

Your original file is never changed. Nothing is uploaded: everything runs on your own computer.

## Quick start

1. On this page, choose **Code > Download ZIP**, then right-click the ZIP and choose **Extract All**.
2. Drag one or more videos onto `compress-video.bat`. Or double-click it and choose the videos.
3. The first time, it offers to install FFmpeg. Type `y` and press Enter.
4. Leave the window open until it says **DONE**.

The new video appears beside the original, with `_compressed` added to its name.

If Windows shows a blue "Windows protected your PC" box, choose **More info > Run anyway**. It appears because the file came from the internet. Both files are plain text, so you can open them in Notepad and read them first.

## Requirements

| | |
|---|---|
| System | Windows 10 or 11, 64-bit |
| PowerShell | 5.1 or later (already part of Windows) |
| FFmpeg | A full build with SVT-AV1 and VMAF. The script offers to install it with winget |
| File size | Up to 2 GB per video by default |
| Free disk space | About the size of the original video, plus temporary samples of about 2 GB at 1080p or 10 GB at 4K |
| Graphics card | Not needed |

To install FFmpeg yourself:

```powershell
winget install --id Gyan.FFmpeg -e
```

## How much smaller?

Up to about 80%, and sometimes more. It depends on the video:

| Video | What to expect |
|---|---|
| Phone, camera, screen-recorder and editing-software exports | Usually the biggest savings |
| Downloads from YouTube, WhatsApp or social media | Little or none, because they are already compressed |
| Heavy grain, confetti, water, fast movement | Smaller savings, because detail costs space |

If a video would not shrink by at least 10% at full quality, the script says so and makes nothing.

## How it works

1. **Samples.** It takes up to six 6-second samples spread across the video.
2. **Quality search.** It compresses the samples with AV1 at different strengths and scores each one against the original with VMAF, Netflix's picture quality measure (0 to 100). It keeps the strongest setting that averages at least 97, with the worst 5% of frames still scoring at least 94.
3. **Compression.** It compresses the whole video with that setting.
4. **Checks.** It confirms that the length matches and that the sound is identical. If either check fails, the new file is removed.

This is visually near-lossless, not mathematically lossless. Keep your original if you plan to edit the video again.

## Specifications

| | |
|---|---|
| Video | AV1 (SVT-AV1), 10-bit 4:2:0, preset 5, CRF chosen per video from 16 to 38 |
| Audio | Every track copied without re-encoding |
| Resolution and frame timing | Unchanged |
| Quality target | VMAF 97 average, 94 for the lowest 5% of frames |
| Output | MP4, or MKV when the sound format does not suit MP4 |
| Input | MP4, MOV, M4V, MKV, AVI, WebM, WMV, MTS, M2TS, TS, MPG, MPEG |
| Not carried over | Subtitle tracks and extra video tracks |

## Settings

Run it from PowerShell to change the defaults:

```powershell
powershell -ExecutionPolicy Bypass -File .\compress-video.ps1 "C:\Videos\holiday.mp4" -TargetMean 95 -TargetLow 90
```

| Setting | Default | What it does |
|---|---|---|
| `-TargetMean` | 97 | Average quality to keep. Lower gives smaller files |
| `-TargetLow` | 94 | Quality the weakest frames must keep |
| `-Preset` | 5 | Speed, 0 to 13. Higher is faster with slightly larger files |
| `-MaxSizeGB` | 2 | Largest file it will accept |

## Good to know

- **It is slow.** AV1 takes a lot of work, and a long video can take hours on an older computer. The script gives an estimate before the main step.
- **Playback.** Current versions of Chrome, Edge, Firefox and VLC play AV1. Older TVs, phones and Apple devices may not.
- **File names containing `&`** can fail when dragged onto the `.bat`. Double-click it and choose the video instead.

## Files

| File | Purpose |
|---|---|
| `compress-video.bat` | The file you double-click or drag videos onto |
| `compress-video.ps1` | The script that does the work |

## Licence

[MIT](LICENSE). FFmpeg is a separate project with its own licence and is not included here.

Made by [Antarang Das](https://www.antarangdas.com).
