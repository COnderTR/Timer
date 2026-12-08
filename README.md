# Timer by CNDER

A small timer program for Windows. I first wrote it as a batch script when I was 13 (2021).
Since version 2.3 it has been improved with Claude, and since 3.0 it is a PowerShell window.

**Current version: 8.1**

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
- Snooze button, +1 / -1 minute while running, a warning before the end, repeating alarm
- `SPEAK:` command that reads a text aloud, window on top, today's time, streak and daily goal in Statistics, close to tray, cancel without asking
- Languages: English, Türkçe, Deutsch (beta), Русский (beta), 简体中文 (beta), Español (beta), Français (beta), Italiano (beta), Português (beta), 日本語 (beta)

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

### Log format

`timer.log` records everything Timer does, one line per event, so problems can be found:

```
[2026-12-06 23:07:12.345] INFO  #1a2b TIMER    DONE   COUNTDOWN 5 | run=3 planned_s=5 actual_s=5.012 late_ms=12
```

- Date and time with milliseconds.
- Level: `DEBUG`, `INFO`, `WARN` or `ERROR`.
- `#1a2b` is the id of one Timer window. Two open windows write to the same log.
- Area: `APP`, `ENV`, `SETTINGS`, `PROFILE`, `TIMER`, `CMD`, `UI`, `GAME`, `MINI`, `STATS`, `TOOLS`, `UPDATE`, `INSTALL`, `LOG` or `PS`.
- After ` | ` come the details as `key=value`.
  - Values with spaces are in quotes, and a quote inside is written twice.
  - Line breaks are written as `\n`.
  - Numbers always use a dot.

When the log is bigger than 1 MB, it moves to `timer.log.1`, and older parts move to `.2` and `.3`.
Before the oldest part is removed, its timer results go to `timer.history.log`.
Statistics read the timer results from all of these files.

### Automatic tests

Every push runs the tests in GitHub Actions (`.github/workflows/test.yml`) on Windows:

1. A syntax check of `Timer.ps1`.
2. A check that the Windows helpers in `TimerNative.cs` and `Timer.ps1` are the same.
3. Unit tests (`tests/Run-Tests.ps1`).
4. A build of `Timer.exe`.
5. A self-test with `Timer.ps1` and with `Timer.exe` (`tests/Run-SelfTest.ps1` and `tests/SelfTest.ps1`).

During the self-test, Timer goes through its main features by itself and checks its log.

### Building Timer.exe

```
csc /target:winexe /win32icon:timer.ico /resource:Timer.ps1,Timer.ps1 /out:Timer.exe Program.cs TimerNative.cs
```

(`csc` from .NET Framework 4, or `mcs` from Mono.)
