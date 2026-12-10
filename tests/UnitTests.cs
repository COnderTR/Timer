// Unit tests for the parts of Timer that do not need a window (src/Core.cs).
// Build: csc /out:UnitTests.exe tests\UnitTests.cs src\Core.cs
// Run:   UnitTests.exe                 (all tests, exit code 1 when one fails)
//        UnitTests.exe updatescript <target> <new> <tag> <pid> <file>   (writes the update script, for Run-UpdateTest.ps1)
using System;
using System.Collections.Generic;
using System.Globalization;
using System.IO;
using System.Text;
using System.Threading;
using TimerApp;

static class UnitTests
{
    static int count, fails;

    static void Eq(object actual, object expected, string name)
    {
        count++;
        if (Equals(actual, expected)) Console.WriteLine("ok   " + name);
        else { fails++; Console.WriteLine("FAIL " + name + " : got [" + actual + "], expected [" + expected + "]"); }
    }

    static int Main(string[] args)
    {
        if (args.Length == 6 && args[0] == "updatescript")
        {
            File.WriteAllLines(args[5], Core.UpdateScriptLines(args[1], args[2], args[3], int.Parse(args[4])), Encoding.ASCII);
            return 0;
        }
        // Timer runs on Turkish Windows too: numbers must still use a dot
        Thread.CurrentThread.CurrentCulture = CultureInfo.GetCultureInfo("tr-TR");

        // ---------- log values
        Eq(Core.FormatLogValue(null), "null", "null value");
        Eq(Core.FormatLogValue(true), "true", "bool");
        Eq(Core.FormatLogValue("abc"), "abc", "plain text");
        Eq(Core.FormatLogValue("a b"), "\"a b\"", "text with a space is quoted");
        Eq(Core.FormatLogValue("x\"y"), "\"x\"\"y\"", "quote inside is doubled");
        Eq(Core.FormatLogValue("k=v"), "\"k=v\"", "equals sign is quoted");
        Eq(Core.FormatLogValue(""), "\"\"", "empty text");
        Eq(Core.FormatLogValue(1.5), "1.5", "decimal uses a dot on Turkish Windows");
        Eq(Core.FormatLogValue(TimeSpan.FromMilliseconds(2500)), "2.5", "time span in seconds");
        Eq(Core.FormatLogValue(new[] { 1, 2, 3 }), "1,2,3", "list");
        Eq(Core.FormatLogValue("a\r\nb c"), "\"a\\nb c\"", "line break");
        Eq(Core.FormatLogValue(new DateTime(2026, 12, 7, 1, 2, 3, 45)), "2026-12-07T01:02:03.045", "date");

        // ---------- statistics lines (new and old format)
        var e = Core.GetStatEntry("[2026-12-06 23:44:27.579] INFO  #945d TIMER    DONE   COUNTDOWN 10 | run=1 planned_s=10 actual_s=10.073");
        Eq(e.Kind, "DONE", "new DONE kind");
        Eq(e.Seconds, 10, "new DONE seconds (not the run number)");
        Eq(e.Date, new DateTime(2026, 12, 6, 23, 44, 27), "new DONE date");
        Eq(Core.GetStatEntry("[06.12.2026 19:55:54] DONE   COUNTDOWN 5").Seconds, 5, "old DONE line");
        Eq(Core.GetStatEntry("[06.12.2026 21:24:12] POMO   WORK 60").Kind, "POMO", "old POMO line");
        Eq(Core.GetStatEntry("[2026-12-06 23:59:56.202] INFO  #b08e TIMER    POMO   WORK 60 | run=11 round=1 done=1").Seconds, 60, "new POMO line");
        Eq(Core.GetStatEntry("[2026-12-07 10:00:00.000] INFO  #b08e TIMER    PSTART notepad 12 | run=2 waited_s=12.3").Kind, "PSTART", "program start line");
        Eq(Core.GetStatEntry("[06.12.2026 20:25:34] CANCEL (window closed)").Kind, "CANCEL", "old cancel line");
        Eq(Core.GetStatEntry("[06.12.2026 18:53:54] POMODORO start: 1/1/1 min, rounds: 4"), null, "pomodoro start is not a result");
        Eq(Core.GetStatEntry("[2026-12-09 02:23:04.925] INFO  #1f7f TIMER    SWATCH -35873 | run=1 elapsed_s=-35873.05"), null, "negative stopwatch time (clock change) is not a result");
        Eq(Core.GetStatEntry("[2026-12-07 00:00:56.358] INFO  #b08e TIMER    PHASE  BREAK END 60 | run=11"), null, "break end is not a result");
        Eq(Core.GetStatEntry("[2026-12-07 00:00:56.358] DEBUG #b08e TIMER    DONE   COUNTDOWN 5"), null, "DEBUG lines are not results");
        Eq(Core.GetStatEntry("[2026-12-07 00:00:56.358] INFO  #b08e CMD      DONE   COUNTDOWN 5"), null, "other areas are not results");
        Eq(Core.GetStatEntry("garbage"), null, "garbage line");
        Eq(Core.GetStatEntry("[2026-12-07 10:00:00.000] INFO  #b08e TIMER    DONE   COUNTDOWN 60 | run=3 profile=\"Study reminder 45m\" planned_s=60").Profile, "Study reminder 45m", "profile with spaces");
        Eq(Core.GetStatEntry("[2026-12-07 10:00:00.000] INFO  #b08e TIMER    DONE   EXTRA 300 | run=0 profile=Tea late_ms=3").Profile, "Tea", "profile without quotes");
        Eq(Core.GetStatEntry("[2026-12-07 10:00:00.000] INFO  #b08e TIMER    IDLE    600 | run=4 waited_s=612").Kind, "IDLE", "not used line");
        Eq(Core.GetStatEntry("[2026-12-07 10:00:00.000] INFO  #b08e TIMER    NETIDLE 300 | run=5 waited_s=301").Seconds, 300, "downloads finished line");

        // ---------- commands
        Eq(Core.SplitCommands("MSG: a ;; LOOP").Count, 2, "two commands");
        Eq(Core.SplitCommands("MSG: a ;; LOOP")[1], "LOOP", "second command trimmed");
        Eq(Core.SplitCommands(" ;; ").Count, 0, "empty parts dropped");
        Eq(Core.SplitCommands("SPEAK: hello ;; MSG: a")[0], "SPEAK: hello", "SPEAK command kept as it is");

        // ---------- streak of days
        var today = new DateTime(2026, 12, 8, 15, 0, 0);
        Eq(Core.GetStreak(new DateTime[0], today), 0, "streak: no results");
        Eq(Core.GetStreak(new[] { today.AddHours(-2) }, today), 1, "streak: only today");
        Eq(Core.GetStreak(new[] { today, today.AddDays(-1), today.AddDays(-2), today.AddDays(-4) }, today), 3, "streak: stops at a missing day");
        Eq(Core.GetStreak(new[] { today.AddDays(-1), today.AddDays(-2) }, today), 2, "streak: today not done yet still counts until yesterday");
        Eq(Core.GetStreak(new[] { today.AddDays(-2) }, today), 0, "streak: broken yesterday");
        Eq(Core.GetStreak(new[] { today, today, today.AddMinutes(-30) }, today), 1, "streak: several results on one day count once");

        // ---------- time formats
        Eq(Core.FormatSeconds(65), "01:05", "minutes and seconds");
        Eq(Core.FormatSeconds(3661), "1:01:01", "hours");
        Eq(Core.FormatSeconds(-5), "00:00", "below zero");
        Eq(Core.FormatSpan(TimeSpan.FromMilliseconds(62340)), "01:02.3", "stopwatch tenths");
        Eq(Core.FormatDuration(3725), "1:02:05", "statistics duration");

        // ---------- Log tab filter
        string info = "[2026-12-07 00:01:56.412] INFO  #b08e TIMER    POMO   WORK 60 | run=11";
        string debug = "[2026-12-07 00:01:56.412] DEBUG #b08e UI       Tab opened | tab=2";
        string warn = "[2026-12-07 00:01:56.412] WARN  #b08e APP      Something | times=1";
        string old = "[06.12.2026 19:55:54] DONE   COUNTDOWN 5";
        Eq(Core.TestLogFilter(debug, 0), true, "all: debug shown");
        Eq(Core.TestLogFilter(debug, 1), false, "no details: debug hidden");
        Eq(Core.TestLogFilter(info, 2), true, "timers only: timer line shown");
        Eq(Core.TestLogFilter(debug, 2), false, "timers only: UI line hidden");
        Eq(Core.TestLogFilter(warn, 3), true, "problems: warning shown");
        Eq(Core.TestLogFilter(old, 3), false, "problems: old timer line hidden");
        Eq(Core.TestLogFilter(old, 2), true, "timers only: old line shown");

        // ---------- "At a time" with days (0 Sunday ... 6 Saturday)
        var mon = new DateTime(2026, 12, 7, 10, 0, 0);   // a Monday
        Eq(Core.GetNextClockTime(mon, 23, 30, new int[0]), new DateTime(2026, 12, 7, 23, 30, 0), "later today");
        Eq(Core.GetNextClockTime(mon, 9, 0, new int[0]), new DateTime(2026, 12, 8, 9, 0, 0), "passed today: tomorrow");
        Eq(Core.GetNextClockTime(mon, 9, 0, new[] { 1 }), new DateTime(2026, 12, 14, 9, 0, 0), "only Mondays, passed: next Monday");
        Eq(Core.GetNextClockTime(mon, 23, 0, new[] { 6, 0 }), new DateTime(2026, 12, 12, 23, 0, 0), "weekend only: Saturday");
        Eq(Core.GetNextClockTime(mon, 23, 0, new[] { 1, 2, 3, 4, 5 }), new DateTime(2026, 12, 7, 23, 0, 0), "weekdays: today");

        // ---------- command line
        Eq(Core.ConvertToSeconds("25"), 1500, "plain number is minutes");
        Eq(Core.ConvertToSeconds("90s"), 90, "seconds");
        Eq(Core.ConvertToSeconds("1h30m"), 5400, "hours and minutes");
        Eq(Core.ConvertToSeconds("10min"), 600, "min");
        Eq(Core.ConvertToSeconds("45:00"), 2700, "m:ss");
        Eq(Core.ConvertToSeconds("1:02:03"), 3723, "h:mm:ss");
        Eq(Core.ConvertToSeconds("abc"), -1, "not a time");
        var r = Core.ParseArgs(new[] { "/countdown", "25m", "/cmd", "shutdown /s /t 60", "/mini" });
        Eq(r.Mode, "COUNTDOWN", "args: mode");
        Eq(r.Seconds, 1500, "args: seconds");
        Eq(r.Command, "shutdown /s /t 60", "args: command");
        Eq(r.Mini, true, "args: mini");
        r = Core.ParseArgs(new[] { "-at", "23:30", "--tray" });
        Eq(r.Clock, "23:30", "args: at");
        Eq(r.Tray, true, "args: tray");
        Eq(Core.ParseArgs(new[] { "/what" }).Errors.Count, 1, "args: unknown part");

        // ---------- what is new since an old version
        string wn = "WHAT'S NEW IN 7.0\n- Added A\n\nWHAT'S NEW IN 6.2\n- Fixed B\n\nWHAT'S NEW IN 4.3\n- Added C\n\nWHAT'S NEW IN 4.2\n- Added D\n\nCREDITS\nActual Name: Can";
        string t = Core.GetWhatsNewSince(wn, "4.2", "7.0");
        Eq(t.Contains("IN 7.0") && t.Contains("IN 6.2") && t.Contains("IN 4.3"), true, "what is new: versions after 4.2");
        Eq(t.Contains("IN 4.2") || t.Contains("Added D") || t.Contains("CREDITS"), false, "what is new: not 4.2 itself, not the credits");
        Eq(Core.GetWhatsNewSince(wn, "7.0", "7.0"), "", "what is new: nothing when up to date");
        Eq(Core.GetWhatsNewSince(WhatsNewStub, "8.1", "9.0").StartsWith("WHAT'S NEW IN 9.0"), true, "what is new: 9.0 after 8.1");
        string json = "[{\"tag_name\":\"v7.0\",\"body\":\"- Added A\",\"draft\":false,\"prerelease\":false},{\"tag_name\":\"v6.2\",\"body\":\"- Fixed B\",\"draft\":false,\"prerelease\":false},{\"tag_name\":\"v4.2\",\"body\":\"- Added D\",\"draft\":false,\"prerelease\":false}]";
        string n = Core.GetReleaseNotes(json, "4.2", "7.0", "fallback");
        Eq(n.StartsWith("Timer 7.0") && n.Contains("Timer 6.2") && !n.Contains("Added D"), true, "release notes: all versions in between, newest first");
        Eq(Core.GetReleaseNotes("not json", "4.2", "7.0", "## What's new"), "What's new", "release notes: fallback when the list is broken");
        Eq(string.Join(",", Core.VersionWarnings("9.1", "9.1", false)), "verReinstall", "same version: installed again");
        Eq(string.Join(",", Core.VersionWarnings("9.2", "9.1", false)), "", "a newer version: no warnings");
        Eq(string.Join(",", Core.VersionWarnings("8.1", "9.1", false)), "verNoSupport,verUpdBack,verSettingsKept", "older version: no support, settings kept");
        Eq(string.Join(",", Core.VersionWarnings("8.1", "9.1", true)), "verNoSupport,verUpdBack,verSettingsKept,verNoWin7", "older PowerShell version on Windows 7");
        Eq(string.Join(",", Core.VersionWarnings("4.1", "9.1", false)), "verNoSupport,verNoUpdLine,verSettingsKept", "4.1 cannot update itself");
        Eq(string.Join(",", Core.VersionWarnings("4.2", "9.1", false)), "verNoSupport,verUpdBack,verSettingsKept", "4.2 can update itself");
        Eq(string.Join(",", Core.VersionWarnings("3.1", "9.1", false)), "verNoSupport,verNoUpdLine,verSettingsKept", "3.1 reads timer.json like 4.x");
        Eq(string.Join(",", Core.VersionWarnings("2.3", "9.1", false)), "verNoSupport,verNoUpdLine,verBatchSettings,verBatchFiles,verVia60", "2.3 is the batch version");
        Eq(string.Join(",", Core.VersionWarnings("8.0", "9.2", false, "ja")), "verNoSupport,verUpdBack,verSettingsKept,verNoLang", "8.0 has no Japanese");
        Eq(string.Join(",", Core.VersionWarnings("7.0", "9.2", false, "tr", true, true)), "verNoSupport,verUpdBack,verSettingsKept", "7.0 starts in the tray");
        Eq(string.Join(",", Core.VersionWarnings("6.2", "9.2", false, "tr", true, true)), "verNoSupport,verUpdBack,verSettingsKept,verStartupWindow", "6.2 starts with its window open");
        Eq(string.Join(",", Core.VersionWarnings("4.4", "9.2", false, "tr", true, true)), "verNoSupport,verUpdBack,verSettingsKept,verStartupOff,verNoUninstall", "4.4 cannot start with Windows or uninstall");
        Eq(Core.NeedsRouteVia60(false, true), true, "only batch files: 6.0");
        Eq(Core.NeedsRouteVia60(true, true), false, "back from 2.3: the newer settings are still there");
        Eq(Core.NeedsRouteVia60(false, false), false, "first start: nothing to take over");
        var cur = (IDictionary<string, object>)Json.Parse("{\"mode\":\"CLOCK\",\"dark\":false,\"lastVersion\":\"6.0\"}");
        var bak = (IDictionary<string, object>)Json.Parse("{\"mode\":\"COUNTDOWN\",\"dark\":true,\"uiSize\":125,\"lastVersion\":\"9.2\",\"lidRestore\":\"x|1|1\"}");
        Eq(string.Join(",", Core.MergeSettings(cur, bak)), "uiSize", "only settings the old version did not know come back");
        Eq(Json.Str(cur, "mode") + "," + Json.Bool(cur, "dark") + "," + Json.Str(cur, "lastVersion"), "CLOCK,False,6.0", "values set in the old version stay");
        var pc = (System.Collections.IList)Json.Parse("[{\"name\":\"A\",\"mode\":\"CLOCK\"},{\"name\":\"B\"}]");
        var pb = (System.Collections.IList)Json.Parse("[{\"name\":\"A\",\"mode\":\"COUNTDOWN\",\"loop\":true},{\"name\":\"C\",\"mode\":\"CLOCK\"}]");
        Eq(Core.MergeProfiles(pc, pb), 1, "profiles: missing fields come back");
        Eq(pc.Count + "," + Json.Str((IDictionary<string, object>)pc[0], "mode") + "," + Json.Bool((IDictionary<string, object>)pc[0], "loop"), "2,CLOCK,True", "profiles: deleted ones stay deleted, old values stay");
        var tags = new List<string> { "v9.0", "v2.3", "v9.1", "v4.0", "v10.0" };
        tags.Sort(Core.CompareTags);
        Eq(string.Join(",", tags), "v10.0,v9.1,v9.0,v4.0,v2.3", "versions are sorted newest first");
        Eq(Core.GetPreviousVersion(null, new[] { "[2026-12-09 03:06:29.568] INFO  #ab50 UPDATE   UPDATE to 9.1 | from=9.1 to=9.1", "[2026-12-09 01:02:36.245] INFO  #945d UPDATE   UPDATE to 3.1 | from=9.1 to=3.1", "[09.12.2026 03:12:36] START  Until 01:00" }, new[] { "mode", "seconds" }, "9.1"), "3.1", "previous version: went to 3.1, then 9.1 installed by hand");
        Eq(Core.GetPreviousVersion(null, new[] { "[2026-12-09 13:50:00.000] INFO  #ab50 UPDATE   UPDATE to 2.3 | from=9.1 to=2.3 exe=false" }, new[] { "mode", "dark" }, "9.1"), "2.3", "previous version: went to the batch version 2.3");
        var clockEnd = new DateTime(2026, 12, 10, 1, 0, 0);
        Eq(Core.ClockEndAfterChange(clockEnd, new DateTime(2026, 12, 9, 0, 47, 6), null), new DateTime(2026, 12, 9, 1, 0, 0), "At a time: clock set back before the time, it comes today");
        Eq(Core.ClockEndAfterChange(clockEnd, new DateTime(2026, 12, 9, 5, 0, 0), null), clockEnd, "At a time: clock set back after the time, still tomorrow");
        Eq(Core.ClockEndAfterChange(clockEnd, new DateTime(2026, 12, 10, 3, 0, 0), null), clockEnd, "At a time: clock set past the time, it ends now");
        Eq(Core.ClockEndAfterChange(clockEnd, new DateTime(2026, 12, 9, 0, 30, 0), new[] { 4 }), clockEnd, "At a time: today is not one of the days");
        Eq(Core.GetPreviousVersion("7.0", new string[0], null, "7.1"), "7.0", "previous version: from the settings");
        Eq(Core.GetPreviousVersion(null, new[] { "[2026-12-07 01:53:01.036] INFO  #8736 UPDATE   UPDATE to 7.1 | from=6.2 to=7.1" }, null, "7.1"), "6.2", "previous version: from the new log");
        Eq(Core.GetPreviousVersion(null, new[] { "[06.12.2026 21:43:08] UPDATE to 4.2", "[06.12.2026 22:27:16] UPDATE to 7.1" }, null, "7.1"), "4.2", "previous version: from the old log");
        Eq(Core.GetPreviousVersion(null, new string[0], new List<string> { "mode", "updates", "dark" }, "7.1"), "4.2", "previous version: from the settings keys");

        // ---------- JSON (settings written by PowerShell and by this version)
        var o = (IDictionary<string, object>)Json.Parse("{\"mode\":  \"COUNTDOWN\", \"seconds\": 300, \"mini\": {\"x\": 5, \"y\": -2}, \"extras\": [], \"dark\": true, \"name\": \"a\\\"b\\u00e7\"}");
        Eq(Json.Str(o, "mode"), "COUNTDOWN", "json: text");
        Eq(Json.Int(o, "seconds"), 300, "json: number");
        Eq(Json.Int(Json.Obj(o, "mini"), "y"), -2, "json: object inside");
        Eq(Json.List(o, "extras").Count, 0, "json: empty list");
        Eq(Json.Bool(o, "dark"), true, "json: bool");
        Eq(Json.Str(o, "name"), "a\"b\u00e7", "json: escapes");
        var back = (IDictionary<string, object>)Json.Parse(Json.Write(o));
        Eq(Json.Str(back, "name") + Json.Int(Json.Obj(back, "mini"), "x"), "a\"b\u00e75", "json: written and read again");
        Eq(Json.List((IDictionary<string, object>)Json.Parse("{\"p\": {\"name\": \"one\"}}"), "p").Count, 1, "json: a single object counts as a list of one");

        // ---------- update script
        var lines = Core.UpdateScriptLines(@"C:\T\Timer.exe", @"C:\T\Timer.exe.new", "9.0", 1234);
        Eq(lines.Exists(l => l.StartsWith("(echo 9.0)> \"") && l.EndsWith("timer.update-pending\"")), true, "update script: pending marker for 7.0 and later");
        Eq(Core.UpdateScriptLines(@"C:\T\Timer.exe", @"C:\T\Timer.exe.new", "6.2", 1234).Exists(l => l.Contains("pending")), false, "update script: no marker before 7.0");

        Console.WriteLine();
        Console.WriteLine((count - fails) + " of " + count + " tests passed");
        return fails > 0 ? 1 : 0;
    }

    const string WhatsNewStub = "WHAT'S NEW IN 9.0\n- Added C#\n\nWHAT'S NEW IN 8.1\n- Added X\n\nCREDITS\n";
}
