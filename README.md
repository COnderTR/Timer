# Timer by CNDER

A small timer program for Windows. I first wrote it as a batch script when I was 13 (2021).
Since version 2.3 it has been improved with Claude. Versions 3.0 to 8.1 were a PowerShell window;
since 9.0 Timer is a C# program (Windows Forms).

**Current version: 9.2** · Website: https://condertr.github.io/Timer/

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
| Windows 7 SP1 | Yes, with .NET Framework 4.5 or newer (free download from Microsoft) |
| Windows 7 without SP1, Vista, XP | No |

PowerShell is not needed any more since 9.0.

## Files

| File | What it is |
|---|---|
| `src/Program.cs` | Start of `Timer.exe`: setup, uninstall and the normal window |
| `src/MainForm.cs` | The window: controls, theme and language |
| `src/TimerLogic.cs` | Profiles, settings, the timer modes, mini mode, statistics, More timers |
| `src/Tools.cs` | Tools, Log tab, updates, install, start with Windows, command line, export and import |
| `src/Events.cs` | Events of the window, the tick and the start |
| `src/Dialogs.cs` | Message box with snooze, CMD Helper, What's new, versions, setup |
| `src/Core.cs` | Log, JSON, time formats, command line, update script (no window; unit tests use it) |
| `src/Lang.cs` | The texts in all languages (English is the base) |
| `src/WhatsNew.cs` | What is new in each version, and the credits |
| `src/SelfTest.cs` | The self-test that runs on GitHub |
| `TimerNative.cs` | Windows helpers (taskbar progress, dark title bar, DPI, game mode, wake timer, alarm melody) |
| `legacy/Timer.ps1` | Uploaded to each release for users of the old PowerShell version: it gets Timer.exe once |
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
- Area: `APP`, `ENV`, `SETTINGS`, `PROFILE`, `TIMER`, `CMD`, `UI`, `GAME`, `MINI`, `STATS`, `TOOLS`, `UPDATE`, `INSTALL`, `LOG` or `TEST`.
- After ` | ` come the details as `key=value`.
  - Values with spaces are in quotes, and a quote inside is written twice.
  - Line breaks are written as `\n`.
  - Numbers always use a dot.

When the log is bigger than 1 MB, it moves to `timer.log.1`, and older parts move to `.2` and `.3`.
Before the oldest part is removed, its timer results go to `timer.history.log`.
Statistics read the timer results from all of these files.

### Automatic tests

Every push runs the tests in GitHub Actions (`.github/workflows/test.yml`) on Windows:

1. A build of `Timer.exe` and `tests/UnitTests.exe`.
2. Unit tests (`tests/UnitTests.cs`).
3. A test of the update script (`tests/Run-UpdateTest.ps1`).
4. A self-test with `Timer.exe` (`tests/Run-SelfTest.ps1` and `src/SelfTest.cs`).

During the self-test, Timer goes through its main features by itself and checks its log.

### Building Timer.exe

```
csc /target:winexe /win32icon:timer.ico /r:System.Speech.dll /r:System.IO.Compression.dll /r:System.IO.Compression.FileSystem.dll /out:Timer.exe src\*.cs TimerNative.cs
```

(`csc` from .NET Framework 4.5 or newer, or `mcs` from Mono.)
