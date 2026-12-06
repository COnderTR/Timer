@echo off
rem Starts Timer (PowerShell, built into Windows)
start "" powershell -NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -STA -File "%~dp0Timer.ps1" %*
