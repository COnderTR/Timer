// What is new in each version and the credits (shown in About and after an update)
namespace TimerApp {
    static class WhatsNew {
        public const string Text =
            "WHAT'S NEW IN 9.3\n" +
            "- Added phone notifications (Settings > Phone): when a timer ends, the free ntfy app on your phone shows it; commands can send one with PHONE: text\n" +
            "- Added \"Start (last settings)\" to the tray menu\n" +
            "- Fixed: when a new version does not open, Timer puts the old version back by itself within seconds (and logs every step of the update)\n" +
            "\n" +
            "WHAT'S NEW IN 9.2\n" +
            "- Added window size: drag the window border (everything grows with it while you drag), maximize, or choose it in Settings > Appearance\n" +
            "- Added full screen mode (F11 or the Full screen button): the time as big as the screen\n" +
            "- Added a choice of font and text size (Settings > Appearance)\n" +
            "- Added an option to keep running when the laptop lid is closed (the PC does not sleep until the timer ends)\n" +
            "- Added a new window for other versions: what each version is, what changes when you install it and what is new in it\n" +
            "- Added copies of the versions you used: switching back and forth needs no download and works offline\n" +
            "- Added: settings an older version does not know come back when you return to a newer one\n" +
            "- Added: Start with Windows, the shortcuts and Windows apps follow the version in use\n" +
            "- Added buttons in the taskbar preview: pause / resume, +1 minute and cancel\n" +
            "- Added \"Follow the Windows theme\" (Settings > Appearance): light or dark changes with Windows\n" +
            "- Added: Setup offers to close an open Timer instead of stopping\n" +
            "- Fixed Timer 3.x settings asking for the Timer 6.0 detour: only the batch version (2.x) needs it\n" +
            "- Fixed updates failing while another Timer window was open (in the tray or on another screen): Timer offers to close it\n" +
            "- Fixed the update waiting too short when Timer.exe was still in use, and saying nothing when it gave up\n" +
            "- Fixed Timer in a linked folder (junction) being taken for another copy\n" +
            "\n" +
            "WHAT'S NEW IN 9.1\n" +
            "- Added modern scroll bars (dark in the dark theme)\n" +
            "- Added a notification when the Windows clock is changed while a timer runs\n" +
            "- Added warnings before going back to an older version: no updates, no support, settings that are lost\n" +
            "- Added an offer to go through Timer 6.0 when settings of Timer 3.1 or older are found\n" +
            "- Added Timer 2.3, 3.1 and 4.0 to the list of versions; Timer 2.3 (batch) is installed right from Timer\n" +
            "- Removed the page name that popped up over the page bar\n" +
            "- Fixed snooze: the snoozed timer runs its command again instead of only a message\n" +
            "- Fixed the Start button not working after the Windows clock was changed\n" +
            "- Fixed timers and the stopwatch going wrong when the Windows clock is changed\n" +
            "- Fixed the order of the list of versions: newest first\n" +
            "- Fixed the command helper replacing the command: it now adds to it with ;;\n" +
            "- Fixed What's new and the Timer 6.0 offer not showing when Timer was installed again over an old version\n" +
            "- Fixed the \"At a time\" timer not going off when the Windows clock was set back before its time\n" +
            "\n" +
            "WHAT'S NEW IN 9.0\n" +
            "- Added a new Timer written in C#: it opens faster and uses less memory\n" +
            "- Added Windows 7 support without PowerShell (only .NET Framework 4.5 is needed)\n" +
            "- Added a new design: cards, round buttons, switches and day chips\n" +
            "- Added a bar under the time that fills up while the timer runs\n" +
            "- Added statistics tiles and a smoother chart\n" +
            "- Added a title bar in the color of the page bar (Windows 11)\n" +
            "- Added round corners to the mini timer (Windows 11)\n" +
            "- Added the Timer website: condertr.github.io/Timer\n" +
            "- Removed the PowerShell version (Timer.ps1 and Timer.bat); Timer.bat users get Timer.exe once\n" +
            "\n" +
            "WHAT'S NEW IN 8.1\n" +
            "- Added a new look: flat buttons, a page bar at the top and a filled Start button\n" +
            "- Added clearer numbers for the time\n" +
            "\n" +
            "WHAT'S NEW IN 8.0\n" +
            "- Added a Snooze button to the message box\n" +
            "- Added +1 / -1 minute while a Countdown or Pomodoro runs (keys + and -, tray and mini menus)\n" +
            "- Added a warning a few minutes before the end\n" +
            "- Added the SPEAK: command that reads a text aloud\n" +
            "- Added repeating the alarm until the message is closed\n" +
            "- Added keeping the Timer window on top\n" +
            "- Added today's time and your streak of days to Statistics\n" +
            "- Added a daily goal to Statistics\n" +
            "- Added cancelling a timer without a question (Settings)\n" +
            "- Added keeping Timer in the tray when the window is closed (Settings)\n" +
            "- Added Spanish, French, Italian, Portuguese and Japanese (all beta)\n" +
            "- Fixed Start running again when Enter or Space was pressed as a timer ended\n" +
            "- Fixed the last option of CMD Helper being covered\n" +
            "- Fixed a warning in the log when the window was busy with no timer running\n" +
            "- Fixed closed message boxes staying in memory\n" +
            "\n" +
            "WHAT'S NEW IN 7.1\n" +
            "- Added a list of everything new since your version when updating\n" +
            "- Added a \"What's new\" window after an update from an older version\n" +
            "- Added optimisations\n" +
            "- Fixed the statistics log line when there is one result\n" +
            "- Fixed TimerSetup.exe making profiles.json and timer.log in its folder\n" +
            "\n" +
            "WHAT'S NEW IN 7.0\n" +
            "- Added More timers: several countdowns at the same time\n" +
            "- Added \"When the PC is not used\" and \"When downloads finish\" modes\n" +
            "- Added days for \"At a time\" (for example only on weekdays)\n" +
            "- Added quick buttons: 5, 10, 25 and 60 minutes\n" +
            "- Added a progress bar and the phase to the mini timer\n" +
            "- Added keyboard shortcuts everywhere (Ctrl+Alt+F9, F10, F11)\n" +
            "- Added starting Timer with Windows\n" +
            "- Added the command line: Timer.exe /countdown 25m /cmd \"...\"\n" +
            "- Added three alarm sounds and your own sound file\n" +
            "- Added statistics by profile, a 30-day chart and CSV export\n" +
            "- Added Report a problem (one zip with the logs)\n" +
            "- Added export and import of settings and profiles\n" +
            "- Added going back to the previous version and installing another version\n" +
            "- Added going back by itself when a new version does not open\n" +
            "- Added asking to open the installed Timer when a copy is started\n" +
            "- Fixed long settings pages not fitting on small screens\n" +
            "- Fixed old profiles losing their sound setting\n" +
            "\n" +
            "WHAT'S NEW IN 6.2\n" +
            "- Fixed \"Delete Timer\" leaving Timer.exe and the log behind\n" +
            "- Fixed uninstalling failing when the message stayed open for a few seconds\n" +
            "\n" +
            "WHAT'S NEW IN 6.1\n" +
            "- Added alarm volume in Settings\n" +
            "- Removed importing from the old batch version\n" +
            "- Removed unused code\n" +
            "\n" +
            "WHAT'S NEW IN 6.0\n" +
            "- Added keeping the PC awake while a timer runs\n" +
            "- Added waking the PC from sleep when the time is up\n" +
            "- Added the \"When a program starts\" mode\n" +
            "- Added automatic tests on GitHub\n" +
            "- Added a faster start and lower memory use\n" +
            "- Fixed timers ending up to 0.1 seconds late\n" +
            "\n" +
            "WHAT'S NEW IN 5.3\n" +
            "- Added a much more detailed log for finding problems\n" +
            "- Added a filter to the Log tab\n" +
            "- Added updating to a fixed build of the same version\n" +
            "- Removed windowed full screen from game mode\n" +
            "- Fixed game mode turning on when no game is open, which hid the message box and opened the mini timer\n" +
            "- Fixed the click-through option being cut off in Mini mode settings\n" +
            "\n" +
            "WHAT'S NEW IN 5.2\n" +
            "- Fixed \"When a program closes\" waiting for Timer itself\n" +
            "- Fixed empty lines in the log when there is no command\n" +
            "\n" +
            "WHAT'S NEW IN 5.1\n" +
            "- Added LOOP together with other commands\n" +
            "- Added a tip for writing several commands\n" +
            "- Fixed game mode switching away from the game\n" +
            "- Fixed the mini timer going off the screen when made bigger\n" +
            "- Fixed installing or uninstalling while Timer is open\n" +
            "\n" +
            "WHAT'S NEW IN 5.0\n" +
            "- Added several commands in a row (;;)\n" +
            "- Added game mode\n" +
            "- Added accent colors\n" +
            "- Added Mini mode settings: size, opacity and click-through\n" +
            "- Added a setup program and uninstalling from Windows apps\n" +
            "- Added automatic install when updating from an older version\n" +
            "\n" +
            "WHAT'S NEW IN 4.4\n" +
            "- Added optimisations\n" +
            "\n" +
            "WHAT'S NEW IN 4.3\n" +
            "- Added sharp text and correct sizes on high-DPI screens\n" +
            "- Added saving of every setting right after it changes\n" +
            "- Added a SHA-256 check for downloaded updates\n" +
            "- Added a dark title bar in dark theme\n" +
            "- Fixed the window freezing while checking for updates\n" +
            "- Fixed cut-off Pomodoro labels in some languages\n" +
            "- Fixed profiles loading while scrolling through the list\n" +
            "\n" +
            "WHAT'S NEW IN 4.2\n" +
            "- Added automatic update check from GitHub\n" +
            "- Added a \"Check for updates now\" button\n" +
            "- Removed the beep in the last 10 seconds\n" +
            "\n" +
            "WHAT'S NEW IN 4.1\n" +
            "- Added an alarm melody when time is out\n" +
            "- Added messages that say what happened\n" +
            "- Added a dark theme that follows the Windows theme by default\n" +
            "- Added saving of all settings, the language and the window position\n" +
            "- Added a \"Settings\" tab in place of \"Tools\"\n" +
            "- Removed voice warnings\n" +
            "- Removed the empty lap box in Stopwatch mode\n" +
            "- Fixed settings not being saved\n" +
            "\n" +
            "WHAT'S NEW IN 4.0\n" +
            "- Added Stopwatch mode with laps\n" +
            "- Added \"When a program closes\" mode\n" +
            "- Added Mini mode\n" +
            "- Added a dark theme\n" +
            "- Added a progress bar on the taskbar icon\n" +
            "- Added a Statistics tab\n" +
            "- Added Turkish, German (beta), Russian (beta) and Chinese (beta) languages\n" +
            "\n" +
            "WHAT'S NEW IN 3.1\n" +
            "- Added an .exe version\n" +
            "- Added an icon\n" +
            "- Added a compatibility warning for incompatible Windows versions\n" +
            "- Added \"Minimize to tray\"\n" +
            "- Added better message boxes\n" +
            "- Removed pause from \"At a time\" mode\n" +
            "- Fixed the pause button skipping a second\n" +
            "- Fixed and improved the delete button\n" +
            "\n" +
            "WHAT'S NEW IN 3.0\n" +
            "- Added a PowerShell window instead of the batch menus\n" +
            "- Added \"At a time\" mode\n" +
            "- Added Pomodoro mode\n" +
            "- Added pause and resume\n" +
            "- Added profiles\n" +
            "- Added voice warnings and a beep in the last 10 seconds\n" +
            "- Added a tray icon and background mode\n" +
            "- Added a log\n" +
            "- Added a button to cancel a scheduled shutdown\n" +
            "- Added a separate window for CMD Helper\n" +
            "- Fixed the timer drifting over time\n" +
            "\n" +
            "WHAT'S NEW IN 2.3\n" +
            "- Added minutes input and an mm:ss display\n" +
            "- Added Exit and Back buttons\n" +
            "- Removed old personal details from Credits\n" +
            "- Fixed the voice warning never playing\n" +
            "- Fixed crashes on empty input\n" +
            "- Fixed menus stacking up in the background\n" +
            "- Fixed links and paths with spaces or quotes\n" +
            "\n" +
            "CREDITS\n" +
            "Actual Name: Can\n" +
            "\n" +
            "I wrote this code when I was 13, in 2021.\n" +
            "After that I made Claude do lots of imrpovements and made Claude add lots of features to the program.\n" +
            "Other than that, the last improvement I made was\n" +
            "in 2022, when I was 14.";
    }
}
