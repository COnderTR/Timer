# Timer by CNDER

A small timer program for Windows. I first wrote it as a batch script when I was 13 (2021).
Since version 2.3 it has been improved with Claude, and since 3.0 it is a PowerShell window.

**Current version: 5.3**

## Download

From the [latest release](../../releases/latest):

- **TimerSetup.exe**: installs Timer for your user (Start menu, optional desktop shortcut). Uninstall it from Windows **Settings > Apps**.
- **Timer.exe**: the same program without installing. It is a single file and needs nothing else.

Windows may show a SmartScreen warning because the exe is not signed:
click **More info** and then **Run anyway**.

## Features

- **Countdown**, **At a time** (for example 23:30), **Pomodoro**, **Stopwatch** with laps
- **When a program closes**: waits until a program closes, then runs a command
- Runs a command when the time is out: open a link, run a file, stop a program,
  sleep, shut down, restart, lock the PC or show a message (CMD Helper)
- Profiles, log and statistics
- Mini mode (small window on top, with size, opacity and click-through), tray icon, progress bar on the taskbar icon
- Dark theme, accent colors, alarm melody
- Several commands in a row (`;;`), game mode (no message boxes in full-screen apps)
- Automatic updates: Timer checks the GitHub releases at start and can update itself
- Languages: English, Türkçe, Deutsch (beta), Русский (beta), 简体中文 (beta)

## Requirements

| Windows | Works? |
|---|---|
| Windows 10, 11 | Yes |
| Windows 8, 8.1 | Yes |
| Windows 7 SP1 | Only with PowerShell 3.0 or newer (.NET Framework 4.5.2 + WMF 5.1) |
| Windows 7 without SP1, Vista, XP | No |

On an unsupported version, Timer shows the required and the current versions and does not start.

## Files

| File | What it is |
|---|---|
| `Timer.ps1` | The whole program (PowerShell, UTF-8) |
| `Timer.bat` | Starts `Timer.ps1` without the exe |
| `Program.cs` | Source of `Timer.exe`: checks the Windows version, then runs `Timer.ps1` built into the exe |
| `TimerNative.cs` | Windows helpers built into `Timer.exe` (taskbar progress, dark title bar, DPI). `Timer.ps1` has the same code for `Timer.bat` |
| `timer.ico` | Icon |

Settings, profiles and the log (`timer.json`, `profiles.json`, `timer.log`) are created
next to the program and are not part of this repository.

### Building Timer.exe

```
csc /target:winexe /win32icon:timer.ico /resource:Timer.ps1,Timer.ps1 /out:Timer.exe Program.cs TimerNative.cs
```

(`csc` from .NET Framework 4, or `mcs` from Mono.)
