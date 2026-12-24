@echo off
title Compress Video
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0compress-video.ps1" %*
echo.
pause
