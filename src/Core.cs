// ============================================================
//  Timer by CanOnder - the parts that do not need a window:
//  log, JSON, time formats, command line, statistics lines,
//  "what is new", update script. Unit tests use this file alone.
// ============================================================
using System;
using System.Collections;
using System.Collections.Generic;
using System.Globalization;
using System.IO;
using System.Linq;
using System.Text;
using System.Text.RegularExpressions;

namespace TimerApp
{
    // Ordered key=value pairs for a log line: new LD { { "run", 3 }, { "mode", "COUNTDOWN" } }
    class LD : List<KeyValuePair<string, object>>
    {
        public void Add(string key, object value) { Add(new KeyValuePair<string, object>(key, value)); }
        public object this[string key]
        {
            get { foreach (var p in this) if (p.Key == key) return p.Value; return null; }
            set
            {
                for (int i = 0; i < Count; i++) if (this[i].Key == key) { this[i] = new KeyValuePair<string, object>(key, value); return; }
                Add(key, value);
            }
        }
        public bool Has(string key) { foreach (var p in this) if (p.Key == key) return true; return false; }
    }

    class StatEntry
    {
        public DateTime Date;
        public string Kind;
        public int Seconds;
        public string Profile;
    }

    class TimerArgs
    {
        public string Mode = "";
        public int Seconds = -1;
        public string Clock = "";
        public string Command;
        public string Profile = "";
        public bool Mini;
        public bool Tray;
        public bool Uninstall;
        public List<string> Errors = new List<string>();
    }

    static class Core
    {
        public static readonly CultureInfo Inv = CultureInfo.InvariantCulture;

        // ---------- log values ----------
        public static string FormatLogValue(object v)
        {
            if (v == null) return "null";
            if (v is bool) return (bool)v ? "true" : "false";
            if (v is DateTime) return ((DateTime)v).ToString("yyyy-MM-ddTHH:mm:ss.fff", Inv);
            if (v is TimeSpan) return ((TimeSpan)v).TotalSeconds.ToString("0.###", Inv);
            if (v is double || v is float || v is decimal) return Convert.ToDouble(v, Inv).ToString("0.###", Inv);
            if (v is int || v is long || v is uint || v is ulong || v is short) return Convert.ToString(v, Inv);
            string t;
            if (v is IEnumerable && !(v is string))
            {
                var parts = new List<string>();
                foreach (object o in (IEnumerable)v) parts.Add(Convert.ToString(o, Inv));
                t = string.Join(",", parts);
            }
            else t = Convert.ToString(v, Inv);
            t = Regex.Replace(t, "\r?\n", "\\n").Replace("\t", " ");
            if (t == "" || Regex.IsMatch(t, "[\\s\"=|]")) return "\"" + t.Replace("\"", "\"\"") + "\"";
            return t;
        }

        // ---------- time formats ----------
        public static string FormatSeconds(int seconds)
        {
            if (seconds < 0) seconds = 0;
            var t = TimeSpan.FromSeconds(seconds);
            if (t.TotalHours >= 1) return string.Format(Inv, "{0}:{1:00}:{2:00}", (int)Math.Floor(t.TotalHours), t.Minutes, t.Seconds);
            return string.Format(Inv, "{0:00}:{1:00}", t.Minutes, t.Seconds);
        }

        public static string FormatSpan(TimeSpan t)
        {
            // Stopwatch style with tenths: 1:02:03.4 or 02:03.4
            int tenth = t.Milliseconds / 100;
            if (t.TotalHours >= 1) return string.Format(Inv, "{0}:{1:00}:{2:00}.{3}", (int)Math.Floor(t.TotalHours), t.Minutes, t.Seconds, tenth);
            return string.Format(Inv, "{0:00}:{1:00}.{2}", t.Minutes, t.Seconds, tenth);
        }

        public static string FormatDuration(double seconds)
        {
            var t = TimeSpan.FromSeconds(Math.Round(seconds));
            return string.Format(Inv, "{0}:{1:00}:{2:00}", (int)Math.Floor(t.TotalHours), t.Minutes, t.Seconds);
        }

        // ---------- commands ----------
        public static List<string> SplitCommands(string command)
        {
            // Several commands are written one after another with ;; between them
            var list = new List<string>();
            if (string.IsNullOrEmpty(command)) return list;
            foreach (string p in command.Split(new[] { ";;" }, StringSplitOptions.None))
            {
                string t = p.Trim();
                if (t != "") list.Add(t);
            }
            return list;
        }

        // ---------- streak and "At a time" ----------
        public static int GetStreak(IEnumerable<DateTime> dates, DateTime today)
        {
            // Days in a row with at least one result, ending today (or yesterday when today has none yet)
            var set = new HashSet<DateTime>();
            foreach (var d in dates) set.Add(d.Date);
            DateTime day = today.Date;
            if (!set.Contains(day)) day = day.AddDays(-1);
            int n = 0;
            while (set.Contains(day)) { n++; day = day.AddDays(-1); }
            return n;
        }

        public static DateTime GetNextClockTime(DateTime now, int hour, int minute, ICollection<int> days)
        {
            // The next time HH:mm comes, on one of the days (0 Sunday ... 6 Saturday); no days = any day
            DateTime t = now.Date.AddHours(hour).AddMinutes(minute);
            for (int i = 0; i < 8; i++)
            {
                DateTime c = t.AddDays(i);
                if (c > now && (days == null || days.Count == 0 || days.Contains((int)c.DayOfWeek))) return c;
            }
            return t.AddDays(1);
        }

        // "At a time" after the Windows clock was changed: the next time HH:mm comes on the new clock,
        // but never later than before (a time that was passed by the change still ends now)
        public static DateTime ClockEndAfterChange(DateTime end, DateTime now, ICollection<int> days)
        {
            DateTime next = GetNextClockTime(now, end.Hour, end.Minute, days);
            return next < end ? next : end;
        }

        // ---------- command line ----------
        public static int ConvertToSeconds(string text)
        {
            // 25 = 25 minutes, 90s, 10m, 1h30m, 45:00 (m:ss), 1:30:00 (h:mm:ss). -1 when it is not a time.
            string t = (text ?? "").Trim().ToLowerInvariant();
            Match m;
            if (Regex.IsMatch(t, "^\\d+$")) return int.Parse(t, Inv) * 60;
            if ((m = Regex.Match(t, "^(\\d+):(\\d{1,2}):(\\d{1,2})$")).Success) return I(m, 1) * 3600 + I(m, 2) * 60 + I(m, 3);
            if ((m = Regex.Match(t, "^(\\d+):(\\d{1,2})$")).Success) return I(m, 1) * 60 + I(m, 2);
            if (t != "" && (m = Regex.Match(t, "^(?:(\\d+)h)?(?:(\\d+)m(?:in)?)?(?:(\\d+)s)?$")).Success) return I(m, 1) * 3600 + I(m, 2) * 60 + I(m, 3);
            return -1;
        }

        static int I(Match m, int g) { return m.Groups[g].Success && m.Groups[g].Value != "" ? int.Parse(m.Groups[g].Value, Inv) : 0; }

        public static TimerArgs ParseArgs(IList<string> a)
        {
            // Timer.exe /countdown 25m /cmd "shutdown /s /t 60"   /at 23:30   /stopwatch   /pomodoro
            //           /profile "Name"   /mini   /tray (start hidden in the tray)
            var r = new TimerArgs();
            if (a == null) return r;
            for (int i = 0; i < a.Count; i++)
            {
                string word = Regex.Replace((a[i] ?? "").ToLowerInvariant(), "^-{1,2}", "/");
                string next = i + 1 < a.Count ? a[i + 1] : "";
                switch (word)
                {
                    case "/countdown": r.Mode = "COUNTDOWN"; r.Seconds = ConvertToSeconds(next); if (r.Seconds <= 0) r.Errors.Add("countdown " + next); i++; break;
                    case "/at": r.Mode = "CLOCK"; r.Clock = next; if (!Regex.IsMatch(next, "^\\d{1,2}:\\d{2}$")) r.Errors.Add("at " + next); i++; break;
                    case "/stopwatch": r.Mode = "STOPWATCH"; break;
                    case "/pomodoro": r.Mode = "POMODORO"; break;
                    case "/cmd": r.Command = next; i++; break;
                    case "/profile": r.Profile = next; i++; break;
                    case "/mini": r.Mini = true; break;
                    case "/tray": r.Tray = true; break;
                    case "/uninstall": r.Uninstall = true; break;
                    default: r.Errors.Add(a[i]); break;
                }
            }
            return r;
        }

        // ---------- statistics lines ----------
        static readonly Regex NewLine = new Regex("^\\[(\\d{4}-\\d\\d-\\d\\d \\d\\d:\\d\\d:\\d\\d)\\.\\d{3}\\] INFO\\s+#\\w+ TIMER\\s+(.*)$", RegexOptions.Compiled);
        static readonly Regex OldLine = new Regex("^\\[(\\d\\d\\.\\d\\d\\.\\d{4} \\d\\d:\\d\\d:\\d\\d)\\] (.*)$", RegexOptions.Compiled);
        static readonly Regex KindRe = new Regex("^(DONE|PROC|PSTART|IDLE|NETIDLE|POMO|SWATCH|CANCEL)\\b", RegexOptions.Compiled);
        static readonly Regex ProfRe = new Regex(" profile=(\"(?:[^\"]|\"\")*\"|[^ ]+)", RegexOptions.Compiled);

        public static StatEntry GetStatEntry(string line)
        {
            // A timer result from one log line, or null. Reads the new and the old line format.
            if (line == null || line.Length < 25 || line[0] != '[') return null;
            string date, text, fmt;
            if (line[5] == '-')
            {
                var m = NewLine.Match(line);
                if (!m.Success) return null;
                date = m.Groups[1].Value; text = m.Groups[2].Value; fmt = "yyyy-MM-dd HH:mm:ss";
                int bar = text.IndexOf(" | ", StringComparison.Ordinal);
                if (bar >= 0) text = text.Substring(0, bar);
            }
            else
            {
                var m = OldLine.Match(line);
                if (!m.Success) return null;
                date = m.Groups[1].Value; text = m.Groups[2].Value; fmt = "dd.MM.yyyy HH:mm:ss";
            }
            var k = KindRe.Match(text);
            if (!k.Success) return null;
            string kind = k.Groups[1].Value;
            DateTime d;
            if (!DateTime.TryParseExact(date, fmt, Inv, DateTimeStyles.None, out d)) return null;
            int sec = 0;
            var s = Regex.Match(text, "(-?\\d+)\\s*$");
            if (s.Success) int.TryParse(s.Groups[1].Value, NumberStyles.Integer, Inv, out sec);
            // A negative time comes from a clock change in 9.1 and before: not a real result
            if (sec < 0) return null;
            if (kind == "POMO" && !Regex.IsMatch(text, "^POMO\\s+WORK")) return null;
            string prof = "";
            var p = ProfRe.Match(line);
            if (p.Success)
            {
                prof = p.Groups[1].Value;
                if (prof.StartsWith("\"")) prof = prof.Substring(1, prof.Length - 2).Replace("\"\"", "\"");
            }
            return new StatEntry { Date = d, Kind = kind, Seconds = sec, Profile = prof };
        }

        public static bool TestLogFilter(string line, int filter)
        {
            // 0 all, 1 no DEBUG, 2 timers only, 3 warnings and errors
            if (filter <= 0) return true;
            bool isNew = line.Length > 40 && line[5] == '-';
            if (!isNew) return filter != 3;             // old lines are timer lines
            string level = line.Substring(26, 5).Trim();
            switch (filter)
            {
                case 1: return level != "DEBUG";
                case 2: return line.Length > 44 && line.Substring(38, 8).Trim() == "TIMER";
                case 3: return level == "WARN" || level == "ERROR";
            }
            return true;
        }

        // ---------- versions, "what is new" ----------
        public static Version ParseVersion(string s)
        {
            Version v;
            s = (s ?? "").Trim().TrimStart('v', 'V');
            if (Version.TryParse(s, out v)) return v;
            int n;
            if (int.TryParse(s, NumberStyles.Integer, Inv, out n)) return new Version(n, 0);
            return null;
        }

        public static string GetWhatsNewSince(string text, string from, string to)
        {
            // The "WHAT'S NEW IN x" parts for the versions after from up to to (newest first)
            Version vFrom = ParseVersion(from) ?? new Version(0, 0);
            Version vTo = ParseVersion(to);
            if (vTo == null) return "";
            var output = new List<string>();
            bool keep = false;
            foreach (string line in Regex.Split(text, "\r?\n"))
            {
                var m = Regex.Match(line, "^WHAT'S NEW IN (\\S+)\\s*$");
                if (m.Success)
                {
                    Version v = ParseVersion(m.Groups[1].Value);
                    keep = v != null && v > vFrom && v <= vTo;
                    if (keep && output.Count > 0) output.Add("");
                }
                else if (Regex.IsMatch(line, "^CREDITS\\s*$")) break;
                if (keep && line.Trim() != "") output.Add(line);
            }
            return string.Join("\r\n", output);
        }

        static string CleanNotes(string t)
        {
            t = (t ?? "").Replace("\r", "");
            t = Regex.Replace(t, "(?m)^#+\\s*", "");
            return t.Replace("**", "").Trim();
        }

        public static string GetReleaseNotes(string json, string from, string to, string fallback)
        {
            // The notes of every release after from up to to, newest first ("Timer 6.2" + its lines)
            Version vFrom = ParseVersion(from) ?? new Version(0, 0);
            Version vTo = ParseVersion(to);
            if (!string.IsNullOrEmpty(json) && vTo != null)
            {
                try
                {
                    var rels = Json.Parse(json) as IList;
                    var list = new List<KeyValuePair<Version, string>>();
                    if (rels != null)
                        foreach (object o in rels)
                        {
                            var r = o as IDictionary<string, object>;
                            if (r == null || Json.Bool(r, "draft") || Json.Bool(r, "prerelease")) continue;
                            Version v = ParseVersion(Json.Str(r, "tag_name"));
                            if (v == null) continue;
                            if (v > vFrom && v <= vTo) list.Add(new KeyValuePair<Version, string>(v, "Timer " + v + "\n" + CleanNotes(Json.Str(r, "body"))));
                        }
                    if (list.Count > 0)
                        return string.Join("\n\n", list.OrderByDescending(x => x.Key).Select(x => x.Value)).Replace("\n", "\r\n");
                }
                catch { }
            }
            return CleanNotes(fallback).Replace("\n", "\r\n");
        }

        // ---------- Going back to an older version ----------
        // What each version of Timer can do (from the history of the releases)
        public class VersionFacts
        {
            public string Kind;          // "batch" (2.x), "ps" (3.0 PowerShell window), "psexe" (3.1 - 8.1 .exe), "cs" (9.0 and newer)
            public bool SelfUpdate;      // its own update check (4.2)
            public bool Startup;         // start with Windows, install, Windows apps entry (5.0)
            public bool TrayArg;         // starts in the tray with /tray (7.0)
            public bool Undo;            // Undo update and the safe update check (7.0)
            public bool Win7;            // runs on Windows 7 without PowerShell (9.0)
            public string[] Langs;       // languages it has
        }
        public static VersionFacts Facts(Version v)
        {
            var f = new VersionFacts();
            f.Kind = v < new Version(3, 0) ? "batch" : v < new Version(3, 1) ? "ps" : v < new Version(9, 0) ? "psexe" : "cs";
            f.SelfUpdate = v >= new Version(4, 2);
            f.Startup = v >= new Version(5, 0);
            f.TrayArg = v >= new Version(7, 0);
            f.Undo = v >= new Version(7, 0);
            f.Win7 = v >= new Version(9, 0);
            f.Langs = v < new Version(4, 0) ? new[] { "en" }
                : v < new Version(8, 0) ? new[] { "en", "tr", "de", "ru", "zh" }
                : v < new Version(8, 1) ? new[] { "en", "tr", "de", "ru", "zh", "es", "fr" }
                : new[] { "en", "tr", "de", "ru", "zh", "es", "fr", "it", "pt", "ja" };
            return f;
        }

        // What happens when Timer {tag} is installed instead of {current}: Lang keys of the lines to show.
        // lang: the language in use; startup: Timer starts with Windows; installed: in Windows apps
        public static List<string> VersionWarnings(string tag, string current, bool win7, string lang = "en", bool startup = false, bool installed = false)
        {
            var list = new List<string>();
            Version t = ParseVersion(tag), c = ParseVersion(current);
            if (t == null || c == null) return list;
            if (t == c) { list.Add("verReinstall"); return list; }
            if (t > c) return list;   // a newer version: a normal update
            var f = Facts(t);
            list.Add("verNoSupport");
            list.Add(f.SelfUpdate ? "verUpdBack" : "verNoUpdLine");      // no updater before 4.2
            if (f.Kind == "batch")
            {
                list.Add("verBatchSettings"); list.Add("verBatchFiles");
                list.Add("verVia60");                                     // its config.bat comes over only through 6.0
            }
            else list.Add("verSettingsKept");                             // settings it does not know are kept for the way back
            if (Array.IndexOf(f.Langs, lang) < 0) list.Add("verNoLang");
            if (startup && !f.Startup) list.Add("verStartupOff");
            else if (startup && !f.TrayArg) list.Add("verStartupWindow");
            if (installed && !f.Startup) list.Add("verNoUninstall");
            if (win7 && !f.Win7) list.Add("verNoWin7");                  // PowerShell versions
            return list;
        }

        // Files of the batch version (2.x) were found and there are no settings of a newer version yet:
        // only Timer 6.0 takes them over (after a trip to 2.3 the settings of the newer version are still there)
        public static bool NeedsRouteVia60(bool hasSettings, bool batchFiles)
        {
            return batchFiles && !hasSettings;
        }

        // ---------- Back from an older version ----------
        // Settings the older version did not know (so it left them out) come back from the copy made before the switch
        static readonly string[] NoMerge = { "lastVersion", "lidRestore" };
        public static List<string> MergeSettings(IDictionary<string, object> current, IDictionary<string, object> backup)
        {
            var added = new List<string>();
            if (current == null || backup == null) return added;
            foreach (var kv in backup)
                if (!current.ContainsKey(kv.Key) && Array.IndexOf(NoMerge, kv.Key) < 0) { current[kv.Key] = kv.Value; added.Add(kv.Key); }
            return added;
        }
        // The same for each profile (matched by name); profiles deleted in the older version stay deleted
        public static int MergeProfiles(IList current, IList backup)
        {
            int n = 0;
            if (current == null || backup == null) return 0;
            foreach (object o in current)
            {
                var p = o as IDictionary<string, object>;
                if (p == null) continue;
                foreach (object b in backup)
                {
                    var q = b as IDictionary<string, object>;
                    if (q == null || Json.Str(q, "name") != Json.Str(p, "name")) continue;
                    foreach (var kv in q) if (!p.ContainsKey(kv.Key)) { p[kv.Key] = kv.Value; n++; }
                    break;
                }
            }
            return n;
        }

        // Newest version first; tags that are not versions go last
        public static int CompareTags(string a, string b)
        {
            Version x = ParseVersion(a), y = ParseVersion(b);
            if (x == null || y == null) return (x == null ? 1 : 0) - (y == null ? 1 : 0);
            return y.CompareTo(x);
        }

        public static string GetPreviousVersion(string lastVersion, IList<string> lines, ICollection<string> savedKeys, string current)
        {
            // Which version ran before this one, to show what is new since then:
            // 1. timer.json of 7.1 and later remembers it
            // 2. the log of 5.3 and later: "UPDATE to 7.1 | from=6.2"
            // 3. the old log: the "UPDATE to" line before the last one
            // 4. settings that only some versions have (rough)
            if (!string.IsNullOrEmpty(lastVersion)) return lastVersion;
            // The last update in the log decides: to this version -> the version it came from;
            // to another version -> that version ran last (and this one was installed again by hand)
            var oldList = new List<string>();
            foreach (string l in lines)
            {
                var m = Regex.Match(l, "^\\[\\d\\d\\.\\d\\d\\.\\d{4} [\\d:]+\\] UPDATE to ([0-9.]+)");
                if (m.Success) oldList.Add(m.Groups[1].Value);
            }
            for (int i = lines.Count - 1; i >= 0; i--)
            {
                var m = Regex.Match(lines[i], "UPDATE to ([0-9.]+) \\| from=([0-9.]+)");
                if (m.Success) return m.Groups[1].Value == current ? m.Groups[2].Value : m.Groups[1].Value;
                m = Regex.Match(lines[i], "^\\[\\d\\d\\.\\d\\d\\.\\d{4} [\\d:]+\\] UPDATE to ([0-9.]+)");
                if (m.Success)
                {
                    // The old log (5.2 and before) has no "from": the update line before it
                    if (m.Groups[1].Value != current) return m.Groups[1].Value;
                    if (oldList.Count >= 2) return oldList[oldList.Count - 2];
                    break;
                }
            }
            if (savedKeys != null)
            {
                if (savedKeys.Contains("volume")) return "6.1";
                if (savedKeys.Contains("awake")) return "6.0";
                if (savedKeys.Contains("game")) return "5.0";
                if (savedKeys.Contains("updates")) return "4.2";
                if (savedKeys.Contains("dark")) return "4.0";
                return "3.1";
            }
            return "";
        }

        // ---------- small .cmd scripts that run after Timer has closed ----------
        public static List<string> WaitLines(int waitPid, int maxSeconds)
        {
            // Start of the scripts: wait until Timer (process waitPid) has closed
            // ping waits a second also without a console window (timeout stops at once there)
            return new List<string> { "@echo off", "set n=0", ":wait", "ping -n 2 127.0.0.1 >nul", "set /a n+=1",
                string.Format(Inv, "tasklist /fi \"PID eq {0}\" 2>nul | find \" {0} \" >nul && if %n% lss {1} goto wait", waitPid, maxSeconds) };
        }

        public static List<string> UpdateScriptLines(string target, string newFile, string tag, int waitPid)
        {
            // The script that swaps Timer.exe after this Timer has closed.
            // The old Timer.exe stays as Timer.exe.old ("Go back to the previous version").
            // Versions from 7.0 on delete timer.update-pending when their window opens;
            // if that does not happen within 15 seconds, the script puts the old version back.
            string dir = Path.GetDirectoryName(target);
            string pending = Path.Combine(dir, "timer.update-pending");
            string failed = Path.Combine(dir, "timer.update-failed");
            string notDone = Path.Combine(dir, "timer.update-notdone");
            // Every step goes to timer.update.log; the next Timer start copies it into timer.log
            string ulog = Path.Combine(dir, "timer.update.log");
            // No brackets in the text: a ")" would end the (echo ...) group
            Func<string, string> say = t => "(echo [%date% %time%] " + t.Replace("(", "[").Replace(")", "]") + ")>> \"" + ulog + "\"";
            var lines = WaitLines(waitPid, 120);
            lines.Insert(1, say("script started, waiting for Timer " + waitPid + " to close"));
            lines.Add(say("old Timer closed after %n% s"));
            lines.Add(string.Format("copy /y \"{0}\" \"{0}.old\" >nul 2>&1", target));
            lines.Add("if errorlevel 1 (" + say("could not keep a copy of the old version") + ") else (" + say("old version kept as .old") + ")");
            // Timer.exe can stay in use a little longer (antivirus, another Timer): try again for a minute
            lines.Add("set m=0");
            lines.Add(":move");
            lines.Add(string.Format("move /y \"{0}\" \"{1}\" >nul 2>&1 && goto moved", newFile, target));
            lines.Add("set /a m+=1");
            lines.Add("if %m% lss 60 (ping -n 2 127.0.0.1 >nul & goto move)");
            // Still in use: the old version opens again and says so
            lines.Add(say("new file still in use after 60 tries, old version stays"));
            lines.Add(string.Format("(echo {0})> \"{1}\"", tag, notDone));
            lines.Add(string.Format("start \"\" \"{0}\"", target));
            lines.Add("del \"%~f0\" & exit /b");
            lines.Add(":moved");
            lines.Add(say("new version put in place"));
            Version v = ParseVersion(tag);
            if (v != null && v >= new Version(7, 0))
            {
                // (echo x)> file: without the brackets "7.1>" would be read as "7." plus "1>"
                lines.Add(string.Format("(echo {0})> \"{1}\"", tag, pending));
                lines.Add(string.Format("start \"\" \"{0}\"", target));
                lines.Add(say("new version started, waiting for its window"));
                // A new version that closes at once (broken file) is found in a few seconds:
                // no process with its name for 5 checks in a row
                string image = Path.GetFileName(target);
                lines.Add("set w=0");
                lines.Add("set g=0");
                lines.Add(":check");
                lines.Add("ping -n 2 127.0.0.1 >nul");
                lines.Add("set /a w+=1");
                lines.Add(string.Format("if not exist \"{0}\" goto ok", pending));
                lines.Add(string.Format("tasklist /fi \"IMAGENAME eq {0}\" 2>nul | find /i \"{0}\" >nul && set g=0 || set /a g+=1", image));
                lines.Add("if %g% geq 5 goto back");
                lines.Add("if %w% lss 15 goto check");
                lines.Add(":back");
                lines.Add(say("new version did not open: checks %w%, not running %g%; putting the old version back"));
                lines.Add(string.Format("del \"{0}\" >nul 2>&1", pending));
                // Copy back; if that fails (file in use), try for half a minute, then move as a last way
                lines.Add("set c=0");
                lines.Add(":copyback");
                lines.Add(string.Format("copy /y \"{0}.old\" \"{0}\" >nul 2>&1 && goto backdone", target));
                lines.Add("set /a c+=1");
                lines.Add("if %c% lss 30 (ping -n 2 127.0.0.1 >nul & goto copyback)");
                lines.Add(string.Format("del /f /q \"{0}\" >nul 2>&1", target));
                lines.Add(string.Format("move /y \"{0}.old\" \"{0}\" >nul 2>&1 && goto backdone", target));
                lines.Add(say("could not put the old version back"));
                lines.Add("del \"%~f0\" & exit /b");
                lines.Add(":backdone");
                lines.Add(say("old version back in place, starting it"));
                lines.Add(string.Format("(echo {0})> \"{1}\"", tag, failed));
                lines.Add(string.Format("start \"\" \"{0}\"", target));
                lines.Add("goto end");
                lines.Add(":ok");
                lines.Add(say("new version opened fine"));
            }
            else lines.Add(string.Format("start \"\" \"{0}\"", target));
            lines.Add(":end");
            lines.Add("del \"%~f0\"");
            return lines;
        }
    }

    // ============================================================
    //  Log (timer.log)
    // ============================================================
    // One line per event. Example:
    //   [2026-12-06 23:07:12.345] INFO  #1a2b TIMER    DONE   COUNTDOWN 5 | run=3 planned_s=5 actual_s=5.012 late_ms=12
    // - date and time with milliseconds
    // - level: DEBUG (details), INFO (normal events), WARN (something odd), ERROR (something failed)
    // - #1a2b: id of this Timer window (two open Timer windows write to the same log)
    // - area: APP, ENV, SETTINGS, PROFILE, TIMER, CMD, UI, GAME, MINI, STATS, TOOLS, UPDATE, INSTALL, LOG, TEST
    // - the event, then after " | " details as key=value
    static class Log
    {
        public static string File = "timer.log";
        public static string HistoryFile = "timer.history.log";
        public static long MaxBytes = 1024 * 1024;   // then the log moves to timer.log.1 and a new part starts
        public const int Keep = 3;                 // timer.log.1 ... timer.log.3
        public static readonly string SessionId = new Random().Next(65536).ToString("x4");
        public static bool NoLog;                  // Timer is being deleted: the log must not come back
        public static readonly List<string> Recent = new List<string>();   // for the Log tab
        public static bool Dirty;
        public static int Writes;
        public static event Action<string> LineWritten;

        public static List<string> Files()
        {
            // Oldest first: timer.log.3, timer.log.2, timer.log.1, timer.log
            var list = new List<string>();
            for (int i = Keep; i >= 1; i--) { string f = File + "." + i; if (System.IO.File.Exists(f)) list.Add(f); }
            if (System.IO.File.Exists(File)) list.Add(File);
            return list;
        }

        static int MoveFiles()
        {
            // The log is too big: timer.log -> timer.log.1 -> ... The oldest part is removed,
            // but its timer results go to timer.history.log first, so Statistics keep them.
            string oldest = File + "." + Keep;
            int kept = 0;
            if (System.IO.File.Exists(oldest))
            {
                var keep = new List<string>();
                foreach (string l in System.IO.File.ReadAllLines(oldest, Encoding.UTF8)) if (Core.GetStatEntry(l) != null) keep.Add(l);
                if (keep.Count > 0) System.IO.File.AppendAllLines(HistoryFile, keep, Encoding.UTF8);
                kept = keep.Count;
                System.IO.File.Delete(oldest);
            }
            for (int i = Keep - 1; i >= 1; i--)
            {
                string f = File + "." + i;
                if (System.IO.File.Exists(f)) { string to = File + "." + (i + 1); if (System.IO.File.Exists(to)) System.IO.File.Delete(to); System.IO.File.Move(f, to); }
            }
            string one = File + ".1";
            if (System.IO.File.Exists(one)) System.IO.File.Delete(one);
            System.IO.File.Move(File, one);
            return kept;
        }

        static string Now() { return DateTime.Now.ToString("yyyy-MM-dd HH:mm:ss.fff", Core.Inv); }

        static void AddLine(string line)
        {
            if (NoLog) return;
            Writes++;
            // Check the size now and then (every 50 lines and on the first one)
            if (Writes % 50 == 1)
            {
                try
                {
                    var fi = new FileInfo(File);
                    if (fi.Exists && fi.Length > MaxBytes)
                    {
                        long size = fi.Length;
                        int kept = MoveFiles();
                        string note = string.Format(Core.Inv, "[{0}] INFO  #{1} LOG      New log part started | previous_bytes={2} max_bytes={3} results_kept_in_history={4}",
                            Now(), SessionId, size, MaxBytes, kept);
                        System.IO.File.AppendAllText(File, note + "\r\n", Encoding.UTF8);
                    }
                }
                catch { }
            }
            // Another Timer window may be writing at the same moment: try again a few times
            for (int t = 0; t < 4; t++)
            {
                try { System.IO.File.AppendAllText(File, line + "\r\n", Encoding.UTF8); break; }
                catch { System.Threading.Thread.Sleep(15); }
            }
            Recent.Add(line);
            if (Recent.Count > 3000) Recent.RemoveRange(0, 500);
            Dirty = true;
            var h = LineWritten;
            if (h != null) h(line);
        }

        public static string Pairs(LD data)
        {
            if (data == null || data.Count == 0) return "";
            var sb = new StringBuilder();
            foreach (var p in data)
            {
                if (sb.Length > 0) sb.Append(' ');
                sb.Append(p.Key).Append('=').Append(Core.FormatLogValue(p.Value));
            }
            return sb.ToString();
        }

        public static void Write(string level, string area, string text, LD data = null) { WriteRaw(level, area, text, Pairs(data)); }

        public static void WriteRaw(string level, string area, string text, string pairs)
        {
            try
            {
                string line = string.Format(Core.Inv, "[{0}] {1} #{2} {3} {4}", Now(), level.PadRight(5), SessionId, area.PadRight(8),
                    Regex.Replace(text ?? "", "\r?\n", "\\n"));
                if (!string.IsNullOrEmpty(pairs)) line += " | " + pairs;
                AddLine(line);
            }
            catch { }
        }

        public static LD Error(Exception e)
        {
            // Details of an error for the log
            var d = new LD { { "error", e.Message }, { "type", e.GetType().FullName } };
            if (e.InnerException != null) d.Add("inner", e.InnerException.Message);
            if (e.StackTrace != null) d.Add("stack", e.StackTrace.Trim());
            return d;
        }

        public static LD With(this LD d, string key, object value) { d[key] = value; return d; }
    }

    // ============================================================
    //  JSON (settings, profiles, GitHub answers)
    // ============================================================
    static class Json
    {
        // Objects become IDictionary<string, object> (key order kept), arrays become List<object>
        public static object Parse(string text)
        {
            int i = 0;
            object v = Value(text, ref i);
            Skip(text, ref i);
            if (i < text.Length) throw new FormatException("JSON: text after the end at " + i);
            return v;
        }

        static void Skip(string s, ref int i) { while (i < s.Length && char.IsWhiteSpace(s[i])) i++; }

        static object Value(string s, ref int i)
        {
            Skip(s, ref i);
            if (i >= s.Length) throw new FormatException("JSON: unexpected end");
            char c = s[i];
            if (c == '{')
            {
                var d = new OrderedDict();
                i++; Skip(s, ref i);
                if (s[i] == '}') { i++; return d; }
                while (true)
                {
                    Skip(s, ref i);
                    string k = Str(s, ref i);
                    Skip(s, ref i);
                    if (s[i] != ':') throw new FormatException("JSON: ':' expected at " + i);
                    i++;
                    d[k] = Value(s, ref i);
                    Skip(s, ref i);
                    if (s[i] == ',') { i++; continue; }
                    if (s[i] == '}') { i++; return d; }
                    throw new FormatException("JSON: ',' or '}' expected at " + i);
                }
            }
            if (c == '[')
            {
                var l = new List<object>();
                i++; Skip(s, ref i);
                if (s[i] == ']') { i++; return l; }
                while (true)
                {
                    l.Add(Value(s, ref i));
                    Skip(s, ref i);
                    if (s[i] == ',') { i++; continue; }
                    if (s[i] == ']') { i++; return l; }
                    throw new FormatException("JSON: ',' or ']' expected at " + i);
                }
            }
            if (c == '"') return Str(s, ref i);
            if (s.Length - i >= 4 && string.CompareOrdinal(s, i, "true", 0, 4) == 0) { i += 4; return true; }
            if (s.Length - i >= 5 && string.CompareOrdinal(s, i, "false", 0, 5) == 0) { i += 5; return false; }
            if (s.Length - i >= 4 && string.CompareOrdinal(s, i, "null", 0, 4) == 0) { i += 4; return null; }
            int start = i;
            while (i < s.Length && "+-0123456789.eE".IndexOf(s[i]) >= 0) i++;
            string num = s.Substring(start, i - start);
            if (num == "") throw new FormatException("JSON: value expected at " + start);
            long lv;
            if (long.TryParse(num, NumberStyles.Integer, Core.Inv, out lv)) return lv;
            return double.Parse(num, NumberStyles.Float, Core.Inv);
        }

        static string Str(string s, ref int i)
        {
            if (s[i] != '"') throw new FormatException("JSON: '\"' expected at " + i);
            i++;
            var sb = new StringBuilder();
            while (true)
            {
                char c = s[i++];
                if (c == '"') return sb.ToString();
                if (c != '\\') { sb.Append(c); continue; }
                char e = s[i++];
                switch (e)
                {
                    case 'n': sb.Append('\n'); break;
                    case 'r': sb.Append('\r'); break;
                    case 't': sb.Append('\t'); break;
                    case 'b': sb.Append('\b'); break;
                    case 'f': sb.Append('\f'); break;
                    case 'u': sb.Append((char)int.Parse(s.Substring(i, 4), NumberStyles.HexNumber, Core.Inv)); i += 4; break;
                    default: sb.Append(e); break;
                }
            }
        }

        public static string Write(object v)
        {
            var sb = new StringBuilder();
            WriteValue(sb, v, 0);
            return sb.ToString();
        }

        static void WriteValue(StringBuilder sb, object v, int depth)
        {
            string ind = new string(' ', (depth + 1) * 4), end = new string(' ', depth * 4);
            if (v == null) { sb.Append("null"); return; }
            if (v is string) { Quote(sb, (string)v); return; }
            if (v is bool) { sb.Append((bool)v ? "true" : "false"); return; }
            if (v is DateTime) { Quote(sb, ((DateTime)v).ToString("o", Core.Inv)); return; }
            if (v is int || v is long || v is short || v is uint || v is ulong) { sb.Append(Convert.ToString(v, Core.Inv)); return; }
            if (v is double || v is float || v is decimal) { sb.Append(Convert.ToDouble(v, Core.Inv).ToString("R", Core.Inv)); return; }
            var dict = v as IDictionary<string, object>;
            if (dict != null)
            {
                if (dict.Count == 0) { sb.Append("{}"); return; }
                sb.Append("{\r\n");
                int n = 0;
                foreach (var p in dict)
                {
                    sb.Append(ind); Quote(sb, p.Key); sb.Append(": ");
                    WriteValue(sb, p.Value, depth + 1);
                    if (++n < dict.Count) sb.Append(',');
                    sb.Append("\r\n");
                }
                sb.Append(end).Append('}');
                return;
            }
            var list = v as IEnumerable;
            if (list != null)
            {
                var items = list.Cast<object>().ToList();
                if (items.Count == 0) { sb.Append("[]"); return; }
                sb.Append("[\r\n");
                for (int k = 0; k < items.Count; k++)
                {
                    sb.Append(ind);
                    WriteValue(sb, items[k], depth + 1);
                    if (k < items.Count - 1) sb.Append(',');
                    sb.Append("\r\n");
                }
                sb.Append(end).Append(']');
                return;
            }
            Quote(sb, Convert.ToString(v, Core.Inv));
        }

        static void Quote(StringBuilder sb, string s)
        {
            sb.Append('"');
            foreach (char c in s)
            {
                switch (c)
                {
                    case '"': sb.Append("\\\""); break;
                    case '\\': sb.Append("\\\\"); break;
                    case '\n': sb.Append("\\n"); break;
                    case '\r': sb.Append("\\r"); break;
                    case '\t': sb.Append("\\t"); break;
                    default:
                        if (c < 32) sb.Append("\\u").Append(((int)c).ToString("x4")); else sb.Append(c);
                        break;
                }
            }
            sb.Append('"');
        }

        // ---------- reading values ----------
        public static object Get(IDictionary<string, object> d, string key)
        {
            object v;
            return d != null && d.TryGetValue(key, out v) ? v : null;
        }
        public static bool Has(IDictionary<string, object> d, string key) { return Get(d, key) != null; }
        public static string Str(IDictionary<string, object> d, string key)
        {
            object v = Get(d, key);
            return v == null ? "" : Convert.ToString(v, Core.Inv);
        }
        public static bool Bool(IDictionary<string, object> d, string key)
        {
            object v = Get(d, key);
            if (v is bool) return (bool)v;
            if (v is long) return (long)v != 0;
            if (v is string) return ((string)v).Equals("true", StringComparison.OrdinalIgnoreCase);
            return false;
        }
        public static int Int(IDictionary<string, object> d, string key, int def = 0)
        {
            object v = Get(d, key);
            if (v is long) return (int)Math.Max(int.MinValue, Math.Min(int.MaxValue, (long)v));
            if (v is double) return (int)(double)v;
            int n;
            if (v is string && int.TryParse((string)v, NumberStyles.Integer, Core.Inv, out n)) return n;
            if (v is bool) return (bool)v ? 1 : 0;
            return def;
        }
        public static IDictionary<string, object> Obj(IDictionary<string, object> d, string key) { return Get(d, key) as IDictionary<string, object>; }
        public static IList List(IDictionary<string, object> d, string key)
        {
            object v = Get(d, key);
            if (v is IList) return (IList)v;
            if (v is IDictionary<string, object>) return new List<object> { v };   // PowerShell writes a list of one as a single object
            return new List<object>();
        }
    }

    // A dictionary that keeps the order of its keys (for JSON files a person may read)
    class OrderedDict : IDictionary<string, object>
    {
        readonly List<string> keys = new List<string>();
        readonly Dictionary<string, object> map = new Dictionary<string, object>();
        public object this[string key]
        {
            get { return map[key]; }
            set { if (!map.ContainsKey(key)) keys.Add(key); map[key] = value; }
        }
        public ICollection<string> Keys { get { return keys.ToList(); } }
        public ICollection<object> Values { get { return keys.Select(k => map[k]).ToList(); } }
        public int Count { get { return keys.Count; } }
        public bool IsReadOnly { get { return false; } }
        public void Add(string key, object value) { if (map.ContainsKey(key)) throw new ArgumentException(key); this[key] = value; }
        public void Add(KeyValuePair<string, object> item) { Add(item.Key, item.Value); }
        public void Clear() { keys.Clear(); map.Clear(); }
        public bool Contains(KeyValuePair<string, object> item) { return map.ContainsKey(item.Key); }
        public bool ContainsKey(string key) { return map.ContainsKey(key); }
        public void CopyTo(KeyValuePair<string, object>[] array, int index) { foreach (var p in this) array[index++] = p; }
        public IEnumerator<KeyValuePair<string, object>> GetEnumerator() { foreach (string k in keys) yield return new KeyValuePair<string, object>(k, map[k]); }
        public bool Remove(string key) { if (!map.Remove(key)) return false; keys.Remove(key); return true; }
        public bool Remove(KeyValuePair<string, object> item) { return Remove(item.Key); }
        public bool TryGetValue(string key, out object value) { return map.TryGetValue(key, out value); }
        IEnumerator IEnumerable.GetEnumerator() { return GetEnumerator(); }
    }
}
