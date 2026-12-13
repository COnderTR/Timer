// ============================================================
//  Timer by CanOnder - profiles, settings and the timer itself
// ============================================================
using System;
using System.Collections;
using System.Collections.Generic;
using System.Diagnostics;
using System.Drawing;
using System.Globalization;
using System.IO;
using System.Linq;
using System.Media;
using System.Net;
using System.Net.NetworkInformation;
using System.Text;
using System.Text.RegularExpressions;
using System.Windows.Forms;

namespace TimerApp
{
    partial class MainForm
    {
        // ---------- state ----------
        public string State = "idle";       // idle, running, paused
        public string RunMode = "";
        public int RunId, LoopCount, Round, Done, Total, LapCount, IdleNeed, ExtraCount, HotkeyLast, TickCount;
        public string RunProfile = "", Phase = "", ClockText = "", ProcName = "";
        public DateTime PhaseStart = DateTime.MinValue, EndTime, EndedAt = DateTime.MinValue, SwStart, ProcSince, ProcCheck,
            NetQuietSince, NetLastTime, WakeAt = DateTime.MinValue, TickLast, LogViewAt;
        public static readonly DateTime SessionStart = DateTime.Now;
        static readonly int SessionTick = Environment.TickCount;
        // How long Timer has run (Windows tick count: right even when the clock was changed)
        public static TimeSpan SessionRan { get { return TimeSpan.FromMilliseconds((uint)unchecked(Environment.TickCount - SessionTick)); } }
        public TimeSpan PauseLeft, SwAccum, LapLast;
        public bool WarnDone, EndArmed, AwakeOn, WakeWarned, AlarmLooping, Deleted, AskInstalled = true, UpdateBusy;
        public bool OldDataAsked, ExampleProfilesMade;
        public bool OmitLastVersion;   // going to a version before 7.1: it does not keep lastVersion up to date
        public HashSet<int> ProcKnown = new HashSet<int>();
        public long NetLastBytes = -1;
        public double NetRate;
        public List<Extra> Extras = new List<Extra>();
        public List<OrderedDict> Profiles = new List<OrderedDict>();
        public Point? MiniPos, WinPos;
        public string SoundFile = "", SkipVersion = "", ExitReason = "";
        public SoundPlayer Alarm;
        object speech;
        public List<StatEntry> StatEntries;
        public List<KeyValuePair<string, int>> ChartData = new List<KeyValuePair<string, int>>();
        OrderedDict lastSaved;
        Point? drag;
        Stopwatch tickWatch = Stopwatch.StartNew();
        int TickMs = Environment.TickCount;

        public void ShiftTimes(TimeSpan d)
        {
            // Moves every time that was taken from the old clock by the change, so nothing ends early or late
            Func<DateTime, DateTime> mv = t => (t == DateTime.MinValue || t == DateTime.MaxValue) ? t : t + d;
            if (State != "idle")
            {
                if (RunMode != "CLOCK") EndTime = mv(EndTime);
                else EndTime = Core.ClockEndAfterChange(EndTime, DateTime.Now, GetClockDays());   // follows the new clock
                PhaseStart = mv(PhaseStart); SwStart = mv(SwStart); ProcSince = mv(ProcSince); ProcCheck = mv(ProcCheck);
                NetQuietSince = mv(NetQuietSince); NetLastTime = mv(NetLastTime);
                if (State == "running" && EndArmed) ResetEndTimer();
            }
            foreach (var x in Extras) x.End = mv(x.End);
            EndedAt = mv(EndedAt);
            LogViewAt = mv(LogViewAt);
            if (Extras.Count > 0) RequestSave();
            UpdateWakeTimer();
        }
        public IDictionary<string, object> Saved;   // timer.json as it was read at the start

        // ============================================================
        //  Alarm, messages, commands
        // ============================================================
        public void NewAlarmSound()
        {
            // The melody is made by the Windows helpers, as loud as Settings > Alarm volume
            if (Alarm != null) return;
            if (cmbMelody.SelectedIndex == 3 && SoundFile != "" && File.Exists(SoundFile))
            {
                try
                {
                    // Own WAV file: played as it is (the volume slider does not change it)
                    Alarm = new SoundPlayer(SoundFile);
                    Alarm.Load();
                    Log.Write("DEBUG", "UI", "Own alarm sound loaded", new LD { { "file", SoundFile } });
                    return;
                }
                catch (Exception e)
                {
                    Alarm = null;
                    Log.Write("WARN", "UI", "Own alarm sound could not be loaded, the melody is used", Log.Error(e));
                }
            }
            try
            {
                byte[] bytes = Native.AlarmWav(trkVolume.Value / 100.0, Math.Max(0, Math.Min(2, cmbMelody.SelectedIndex)));
                Alarm = new SoundPlayer(new MemoryStream(bytes));
                Alarm.Load();
                Log.Write("DEBUG", "UI", "Alarm melody made", new LD { { "bytes", bytes.Length }, { "volume", trkVolume.Value } });
            }
            catch (Exception e)
            {
                Alarm = null;
                Log.Write("WARN", "UI", "Alarm melody could not be made, the Windows sound is used", Log.Error(e));
            }
        }

        public void PlayAlarm(bool repeat = false)
        {
            if (!chkSound.Checked) { Log.Write("DEBUG", "UI", "Alarm off (sound unchecked)"); return; }
            if (trkVolume.Value == 0) { Log.Write("DEBUG", "UI", "Alarm off (volume 0)"); return; }
            NewAlarmSound();
            if (Alarm != null)
            {
                try
                {
                    // Settings > Repeat the alarm: plays until the message box is closed, at most 1 minute
                    if (repeat && chkRepeat.Checked)
                    {
                        Alarm.PlayLooping();
                        AlarmLooping = true;
                        alarmStop.Stop(); alarmStop.Start();
                        Log.Write("DEBUG", "UI", "Alarm played again and again until the message is closed");
                    }
                    else { Alarm.Play(); Log.Write("DEBUG", "UI", "Alarm played"); }
                }
                catch (Exception e) { Log.Write("WARN", "UI", "Alarm could not play", Log.Error(e)); }
            }
            else
            {
                SystemSounds.Exclamation.Play();
                Log.Write("DEBUG", "UI", "Windows sound played instead of the melody");
            }
        }

        public void StopAlarmLoop(string why)
        {
            if (!AlarmLooping) return;
            AlarmLooping = false;
            alarmStop.Stop();
            try { if (Alarm != null) Alarm.Stop(); } catch { }
            Log.Write("DEBUG", "UI", "Repeated alarm stopped", new LD { { "why", why } });
        }

        public void ShowBalloon(string text)
        {
            Log.Write("INFO", "UI", "Tray notification shown", new LD { { "text", text } });
            tray.BalloonTipTitle = "Timer";
            tray.BalloonTipText = text;
            tray.ShowBalloonTip(5000);
        }

        public bool TestGameMode(string why = "")
        {
            // Game mode is on and a game runs in real (exclusive) full screen, in front.
            // Windowed / borderless full screen does not count.
            if (!chkGame.Checked) { Log.Write("DEBUG", "GAME", "Game mode is off", new LD { { "why", why } }); return false; }
            bool on = false;
            string info = "";
            try { on = Native.IsFullscreen(); } catch (Exception e) { Log.Write("WARN", "GAME", "Full-screen check failed", Log.Error(e)); }
            try { info = Native.ScreenInfo(); } catch { }
            Log.WriteRaw("INFO", "GAME", on ? "Real full screen found: game mode active" : "No real full screen: normal behaviour",
                string.Format("why={0} active={1} {2}", Core.FormatLogValue(why), on ? "true" : "false", info));
            return on;
        }

        public void AddSnoozeTimer(string command, string text)
        {
            // The snoozed timer runs the same command again when it ends (LOOP is left out).
            // Without a command it shows the message again.
            int mins = Math.Max(1, (int)nudSnooze.Value);
            int secs = mins * 60;
            string cmd = string.Join(" ;; ", Core.SplitCommands(command ?? "").Where(p => !IsLoop(p)));
            if (cmd == "") cmd = "MSG: " + (string.IsNullOrEmpty(text) ? T("defMsg") : text);
            var x = new Extra { Name = T("snoozeName"), End = DateTime.Now.AddSeconds(secs), Cmd = cmd, Total = secs };
            Extras.Add(x);
            Log.Write("INFO", "TIMER", string.Format("START  EXTRA {0} s", secs), new LD { { "run", 0 }, { "profile", x.Name }, { "command", x.Cmd }, { "ends", x.End }, { "snooze", true } });
            UpdateExtraList();
            SetKeepAwake(State != "idle");
            RequestSave();
        }

        public void Speak(string text)
        {
            // SPEAK: text - Windows reads the text aloud (does not wait)
            if (string.IsNullOrEmpty(text)) return;
            try
            {
                var s = speech as System.Speech.Synthesis.SpeechSynthesizer;
                if (s == null) { s = new System.Speech.Synthesis.SpeechSynthesizer(); speech = s; }
                s.Volume = Math.Max(10, trkVolume.Value);
                s.SpeakAsync(text);
            }
            catch (Exception e) { Log.Write("WARN", "CMD", "The text could not be spoken", Log.Error(e)); }
        }

        public void RunCommand(string command)
        {
            if (string.IsNullOrWhiteSpace(command)) { Log.Write("DEBUG", "CMD", "No command to run"); return; }
            var external = new List<string>();
            var parts = Core.SplitCommands(command);
            int n = 0;
            foreach (string part in parts)
            {
                n++;
                Match m;
                if ((m = Regex.Match(part, @"^MSG:\s*(.*)$", RegexOptions.IgnoreCase)).Success)
                {
                    Log.Write("INFO", "CMD", "Part is a message", new LD { { "part", n }, { "of", parts.Count }, { "text", m.Groups[1].Value } });
                    ShowPopup(m.Groups[1].Value, "Timer", true, command);
                }
                else if ((m = Regex.Match(part, @"^PHONE:\s*(.*)$", RegexOptions.IgnoreCase)).Success)
                {
                    Log.Write("INFO", "CMD", "Part is a phone notification", new LD { { "part", n }, { "of", parts.Count }, { "text", m.Groups[1].Value } });
                    NotifyPhone(m.Groups[1].Value, true);
                }
                else if ((m = Regex.Match(part, @"^SPEAK:\s*(.*)$", RegexOptions.IgnoreCase)).Success)
                {
                    Log.Write("INFO", "CMD", "Part is a text to speak", new LD { { "part", n }, { "of", parts.Count }, { "text", m.Groups[1].Value } });
                    Speak(m.Groups[1].Value);
                }
                else if (part.Equals("LOOP", StringComparison.OrdinalIgnoreCase))
                    Log.Write("DEBUG", "CMD", "Part is LOOP (the timer starts again)", new LD { { "part", n }, { "of", parts.Count } });
                else
                {
                    Log.Write("INFO", "CMD", "Part is a Windows command", new LD { { "part", n }, { "of", parts.Count }, { "command", part } });
                    external.Add(part);
                }
            }
            if (external.Count == 0) return;
            // The other commands run in order, in one hidden window.
            // /s /c "..." keeps the quotes inside the commands as they are
            string argLine = "/s /c \"" + string.Join(" & ", external) + "\"";
            try
            {
                var psi = new ProcessStartInfo("cmd.exe", argLine) { WorkingDirectory = Root, WindowStyle = ProcessWindowStyle.Minimized, UseShellExecute = true };
                var proc = Process.Start(psi);
                Log.Write("INFO", "CMD", "Commands started", new LD { { "cmd_pid", proc == null ? 0 : proc.Id }, { "count", external.Count }, { "cmd_args", argLine }, { "folder", Root } });
            }
            catch (Exception e) { Log.Write("ERROR", "CMD", "Commands could not start", Log.Error(e).With("cmd_args", argLine)); }
        }

        static bool IsMsg(string part) { return part.StartsWith("MSG:", StringComparison.OrdinalIgnoreCase); }
        // The text of the first MSG: part (for the phone notification)
        static string MsgOf(string cmd, string fallback)
        {
            foreach (string p in Core.SplitCommands(cmd ?? ""))
                if (IsMsg(p)) { string t = p.Substring(4).Trim(); if (t != "") return t; }
            return fallback;
        }

        // ---------- Phone notification (ntfy.sh): the ntfy app on the phone shows it ----------
        public static bool ValidTopic(string t) { return Regex.IsMatch(t ?? "", "^[A-Za-z0-9_-]{1,64}$"); }
        public void NotifyPhone(string text, bool always = false)
        {
            string topic = txtTopic.Text.Trim();
            if ((!chkPhone.Checked && !always) || !ValidTopic(topic) || TestMode) return;
            string msg = string.IsNullOrWhiteSpace(text) ? T("endTimeNo") : text;
            var sw = Stopwatch.StartNew();
            RunBackground(() =>
            {
                try { ServicePointManager.SecurityProtocol |= (SecurityProtocolType)3072; } catch { }
                var req = (HttpWebRequest)WebRequest.Create("https://ntfy.sh/" + topic);
                req.Method = "POST";
                req.Timeout = 10000;
                req.UserAgent = "Timer/" + Version;
                req.Headers["Title"] = "Timer";
                req.Headers["Tags"] = "alarm_clock";
                byte[] body = Encoding.UTF8.GetBytes(msg);
                req.ContentType = "text/plain; charset=utf-8";
                req.ContentLength = body.Length;
                using (var s = req.GetRequestStream()) s.Write(body, 0, body.Length);
                using (var r = (HttpWebResponse)req.GetResponse()) return (int)r.StatusCode;
            }, (res, err, ms) =>
            {
                Log.Write(err == null ? "INFO" : "WARN", "APP", err == null ? "Phone notification sent" : "Phone notification failed",
                    new LD { { "topic", topic }, { "text", msg }, { "status", res }, { "error", err }, { "ms", sw.ElapsedMilliseconds } });
            });
        }
        static bool IsSpeak(string part) { return part.StartsWith("SPEAK:", StringComparison.OrdinalIgnoreCase); }
        static bool IsLoop(string part) { return part.Equals("LOOP", StringComparison.OrdinalIgnoreCase); }

        // ============================================================
        //  Profiles (profiles.json)
        // ============================================================
        static string PName(IDictionary<string, object> p) { return Json.Str(p, "name"); }

        public void SaveProfiles()
        {
            var arr = Profiles.OrderBy(PName, StringComparer.CurrentCultureIgnoreCase).ToList();
            try
            {
                File.WriteAllText(ProfileFile, Json.Write(arr), new UTF8Encoding(true));
                Log.Write("DEBUG", "PROFILE", "Profiles saved", new LD { { "count", arr.Count }, { "names", arr.Select(PName).ToList() } });
            }
            catch (Exception e)
            {
                Log.Write("ERROR", "PROFILE", "Profiles could not be saved", Log.Error(e));
                ShowInfo(e.Message);
            }
        }

        static OrderedDict NewProfile(string name, string mode, int seconds, string clock, string command, bool tray)
        {
            return new OrderedDict { { "name", name }, { "mode", mode }, { "seconds", seconds }, { "clock", clock }, { "process", "" },
                { "command", command }, { "sound", true }, { "beep", true }, { "tray", tray } };
        }

        public void ImportProfiles()
        {
            Profiles.Clear();
            if (File.Exists(ProfileFile))
            {
                try
                {
                    string raw = File.ReadAllText(ProfileFile, Encoding.UTF8);
                    object data = raw.Trim() == "" ? null : Json.Parse(raw);
                    var list = data is IList ? (IList)data : new List<object> { data };
                    foreach (object o in list)
                    {
                        var d = o as IDictionary<string, object>;
                        if (d == null || PName(d) == "") continue;
                        var od = d as OrderedDict ?? new OrderedDict();
                        if (od != d) foreach (var kv in d) od[kv.Key] = kv.Value;
                        Profiles.Add(od);
                    }
                    Log.Write("INFO", "PROFILE", "Profiles loaded", new LD { { "count", Profiles.Count }, { "names", Profiles.Select(PName).ToList() } });
                }
                catch (Exception e) { Log.Write("ERROR", "PROFILE", "profiles.json could not be read", Log.Error(e)); }
                return;
            }
            // First start: example profiles
            Log.Write("INFO", "PROFILE", "Example profiles created (first start)");
            ExampleProfilesMade = true;
            Profiles.Add(NewProfile("Shutdown PC in 1 hour", "COUNTDOWN", 3600, "", "shutdown /s /t 60", true));
            Profiles.Add(NewProfile("Bedtime shutdown", "CLOCK", 0, "01:00", "shutdown /s /t 120", true));
            Profiles.Add(NewProfile("Study reminder 45m", "COUNTDOWN", 2700, "", "MSG: Study time is over. Take a break.", false));
            SaveProfiles();
        }

        public OrderedDict FindProfile(string name)
        {
            foreach (var p in Profiles) if (string.Equals(PName(p), name, StringComparison.OrdinalIgnoreCase)) return p;
            return null;
        }

        public void UpdateProfileList(string select = null)
        {
            Loading = true;
            cmbProfile.Items.Clear();
            cmbProfile.Items.Add(T("profChoose"));
            foreach (var p in Profiles.OrderBy(PName, StringComparer.CurrentCultureIgnoreCase)) cmbProfile.Items.Add(PName(p));
            int i = 0;
            if (!string.IsNullOrEmpty(select)) i = Math.Max(0, cmbProfile.Items.IndexOf(select));
            cmbProfile.SelectedIndex = i;
            Loading = false;
        }

        public string GetMode() { return ModeKeys[Math.Max(0, cmbMode.SelectedIndex)]; }

        public void SetMode(string mode)
        {
            int i = Array.IndexOf(ModeKeys, mode);
            cmbMode.SelectedIndex = i < 0 ? 0 : i;
        }

        public void SetClockValue(string text)
        {
            var m = Regex.Match(text ?? "", @"^(\d{1,2}):(\d{2})$");
            if (m.Success && int.Parse(m.Groups[1].Value) < 24 && int.Parse(m.Groups[2].Value) < 60)
                dtClock.Value = DateTime.Today.AddHours(int.Parse(m.Groups[1].Value)).AddMinutes(int.Parse(m.Groups[2].Value));
        }

        public void SetCountdownValue(int seconds)
        {
            seconds = Math.Max(0, Math.Min(seconds, 240 * 3600 + 59 * 60 + 59));
            nudH.Value = seconds / 3600;
            nudM.Value = (seconds % 3600) / 60;
            nudS.Value = seconds % 60;
        }

        public int GetCountdownSeconds() { return (int)nudH.Value * 3600 + (int)nudM.Value * 60 + (int)nudS.Value; }

        static bool BoolOr(IDictionary<string, object> d, string key, string old, bool def)
        {
            if (Json.Get(d, key) != null) return Json.Bool(d, key);
            if (old != null && Json.Get(d, old) != null) return Json.Bool(d, old);
            return def;
        }

        public void UseProfile(IDictionary<string, object> p)
        {
            string mode = Json.Str(p, "mode");
            SetMode(mode);
            if (mode == "CLOCK") { SetClockValue(Json.Str(p, "clock")); SetClockDays(Json.Str(p, "days")); }
            else if (mode == "PROCESS" || mode == "PSTART") cmbProc.Text = Json.Str(p, "process");
            else if (mode == "IDLE" || mode == "NETIDLE")
            {
                if (Json.Int(p, "idleMin") != 0) nudIdleMin.Value = Math.Max(1, Math.Min(1440, Json.Int(p, "idleMin")));
                if (Json.Int(p, "netKb") != 0) nudNetKb.Value = Math.Max(1, Math.Min(100000, Json.Int(p, "netKb")));
            }
            else SetCountdownValue(Json.Int(p, "seconds"));
            cmbCommand.Text = Json.Str(p, "command");
            // Profiles of 4.0 and before have "tts" instead of "sound"
            chkSound.Checked = BoolOr(p, "sound", "tts", true);
            chkBeep.Checked = Json.Bool(p, "beep");
            chkTray.Checked = Json.Bool(p, "tray");
            lblStatus.Text = TF("profLoaded", PName(p));
            Log.Write("INFO", "PROFILE", "Profile loaded", new LD { { "name", PName(p) }, { "mode", mode }, { "seconds", Json.Get(p, "seconds") },
                { "clock", Json.Get(p, "clock") }, { "process", Json.Get(p, "process") }, { "command", Json.Get(p, "command") } });
        }

        public void SaveCurrentAsProfile()
        {
            string mode = GetMode();
            if (mode == "POMODORO" || mode == "STOPWATCH") { ShowInfo(T("profNo")); return; }
            string def = cmbProfile.SelectedIndex > 0 ? (string)cmbProfile.SelectedItem : "";
            string name = Dialogs.InputBox(this, T("profName"), T("saveProfile"), def);
            if (string.IsNullOrWhiteSpace(name)) return;
            name = name.Trim();
            var old = FindProfile(name);
            if (old != null)
            {
                if (!AskYesNo(TF("overwriteQ", name))) return;
                Profiles.Remove(old);
            }
            Profiles.Add(new OrderedDict {
                { "name", name }, { "mode", mode }, { "seconds", GetCountdownSeconds() }, { "clock", dtClock.Value.ToString("HH:mm", Core.Inv) },
                { "process", cmbProc.Text.Trim() }, { "command", cmbCommand.Text.Trim() },
                { "sound", chkSound.Checked }, { "beep", chkBeep.Checked }, { "tray", chkTray.Checked },
                { "days", string.Join(",", GetClockDays()) }, { "idleMin", (int)nudIdleMin.Value }, { "netKb", (int)nudNetKb.Value } });
            Log.Write("INFO", "PROFILE", "Profile saved", new LD { { "name", name }, { "replaced", old != null }, { "mode", mode }, { "command", cmbCommand.Text.Trim() } });
            SaveProfiles();
            UpdateProfileList(name);
            lblStatus.Text = TF("profSaved", name);
        }

        public void RemoveSelectedProfile()
        {
            if (cmbProfile.SelectedIndex <= 0) return;
            string name = (string)cmbProfile.SelectedItem;
            if (!AskYesNo(TF("deleteProfQ", name), MessageBoxIcon.Warning)) return;
            var p = FindProfile(name);
            if (p != null) Profiles.Remove(p);
            Log.Write("INFO", "PROFILE", "Profile deleted", new LD { { "name", name } });
            SaveProfiles();
            UpdateProfileList();
        }

        // ============================================================
        //  Settings (timer.json)
        // ============================================================
        public OrderedDict GetSettingsObject()
        {
            object miniObj = null, winObj = null;
            if (MiniPos.HasValue) miniObj = new OrderedDict { { "x", MiniPos.Value.X }, { "y", MiniPos.Value.Y } };
            if (WindowState == FormWindowState.Normal && Visible) winObj = new OrderedDict { { "x", Location.X }, { "y", Location.Y } };
            else if (WinPos.HasValue) winObj = new OrderedDict { { "x", WinPos.Value.X }, { "y", WinPos.Value.Y } };
            var extras = Extras.Select(x => (object)new OrderedDict { { "name", x.Name }, { "ends", x.End.ToString("o", Core.Inv) }, { "cmd", x.Cmd }, { "total", x.Total } }).ToList();
            return new OrderedDict {
                { "mode", GetMode() }, { "seconds", GetCountdownSeconds() }, { "clock", dtClock.Value.ToString("HH:mm", Core.Inv) },
                { "work", (int)nudWork.Value }, { "brk", (int)nudBreak.Value }, { "lbrk", (int)nudLong.Value }, { "rounds", (int)nudRounds.Value },
                { "process", cmbProc.Text }, { "command", cmbCommand.Text },
                { "sound", chkSound.Checked }, { "beep", chkBeep.Checked }, { "tray", chkTray.Checked }, { "popup", chkPopup.Checked },
                { "lang", LangCode }, { "dark", Dark }, { "mini", miniObj }, { "window", winObj },
                { "statsPeriod", cmbPeriod.SelectedIndex }, { "updates", chkUpdates.Checked }, { "accent", AccentIndex },
                { "game", chkGame.Checked }, { "awake", chkAwake.Checked }, { "wake", chkWake.Checked }, { "volume", trkVolume.Value },
                { "miniSize", cmbMiniSize.SelectedIndex }, { "miniOpacity", trkOpacity.Value }, { "clickThrough", chkClickThrough.Checked },
                { "days", string.Join(",", GetClockDays()) }, { "idleMin", (int)nudIdleMin.Value }, { "netKb", (int)nudNetKb.Value },
                { "melody", cmbMelody.SelectedIndex }, { "soundFile", SoundFile }, { "hotkeys", chkHotkeys.Checked }, { "chartDays", cmbChart.SelectedIndex },
                { "extras", extras }, { "skipVersion", SkipVersion }, { "lastVersion", Version }, { "askInstalled", AskInstalled }, { "oldDataAsked", OldDataAsked },
                { "top", chkTop.Checked }, { "repeatAlarm", chkRepeat.Checked }, { "warnMin", (int)nudWarn.Value }, { "snoozeMin", (int)nudSnooze.Value },
                { "askCancel", chkAskCancel.Checked }, { "closeToTray", chkCloseTray.Checked }, { "goalMin", (int)nudGoal.Value },
                { "uiSize", (int)Math.Round(NormalScale * 100) }, { "font", FontName }, { "fontPt", (int)FontPt }, { "lid", chkLid.Checked }, { "lidRestore", LidRestore }, { "autoTheme", chkAutoTheme.Checked },
                { "phone", chkPhone.Checked }, { "phoneTopic", txtTopic.Text.Trim() } };
        }

        static OrderedDict FlatSettings(OrderedDict o)
        {
            // Settings as simple text values, to see what changed
            var flat = new OrderedDict();
            foreach (var kv in o)
            {
                var d = kv.Value as IDictionary<string, object>;
                if (d != null) flat[kv.Key] = Json.Str(d, "x") + "," + Json.Str(d, "y");
                else if (kv.Key == "extras") flat[kv.Key] = string.Join(",", ((IList)kv.Value).Cast<IDictionary<string, object>>().Select(x => Json.Str(x, "name") + "@" + Json.Str(x, "ends")));
                else flat[kv.Key] = Core.FormatLogValue(kv.Value);
            }
            return flat;
        }

        public void SaveSettings(bool backup = false)
        {
            try
            {
                var obj = GetSettingsObject();
                if (OmitLastVersion) obj.Remove("lastVersion");
                var flat = FlatSettings(obj);
                if (lastSaved != null)
                {
                    foreach (var kv in flat)
                    {
                        string old = lastSaved.ContainsKey(kv.Key) ? (string)lastSaved[kv.Key] : "";
                        if (old == (string)kv.Value) continue;
                        // Window and mini positions change often, they are details
                        string level = new[] { "window", "mini", "statsPeriod", "chartDays", "extras" }.Contains(kv.Key) ? "DEBUG" : "INFO";
                        Log.WriteRaw(level, "SETTINGS", "Changed: " + kv.Key, string.Format("key={0} old={1} new={2}", kv.Key, old, kv.Value));
                    }
                }
                lastSaved = flat;
                string json = Json.Write(obj);
                if (backup && File.Exists(SettingsFile))
                {
                    string old = File.ReadAllText(SettingsFile, Encoding.UTF8);
                    if (old.Trim() != json.Trim())
                    {
                        File.Copy(SettingsFile, SettingsBak, true);
                        Log.Write("DEBUG", "SETTINGS", "Backup made (timer.json.bak)");
                    }
                }
                File.WriteAllText(SettingsFile, json + "\r\n", new UTF8Encoding(true));
            }
            catch (Exception e) { Log.Write("ERROR", "SETTINGS", "Settings could not be saved", Log.Error(e)); }
        }

        public static IDictionary<string, object> ReadSettingsFile(string path)
        {
            if (!File.Exists(path)) { Log.Write("INFO", "SETTINGS", "No settings file", new LD { { "file", path } }); return null; }
            try
            {
                string raw = File.ReadAllText(path, Encoding.UTF8);
                var o = raw.Trim() == "" ? null : Json.Parse(raw) as IDictionary<string, object>;
                Log.Write("INFO", "SETTINGS", "Settings file read", new LD { { "file", path }, { "bytes", new FileInfo(path).Length } });
                // The text as it is, on one line
                Log.Write("DEBUG", "SETTINGS", "Settings file content", new LD { { "json", Regex.Replace(raw, @"\s*\r?\n\s*", "").Trim() } });
                return o;
            }
            catch (Exception e)
            {
                Log.Write("ERROR", "SETTINGS", "Settings file is broken and was not used", Log.Error(e).With("file", path));
                return null;
            }
        }

        static bool Has(IDictionary<string, object> o, string k) { return Json.Get(o, k) != null; }

        public void UseSettings(IDictionary<string, object> o)
        {
            if (o == null) return;
            try
            {
                SetMode(Json.Str(o, "mode"));
                if (Has(o, "seconds")) SetCountdownValue(Json.Int(o, "seconds"));
                SetClockValue(Json.Str(o, "clock"));
                if (Json.Int(o, "work") > 0) nudWork.Value = Math.Min(999, Json.Int(o, "work"));
                if (Json.Int(o, "brk") > 0) nudBreak.Value = Math.Min(999, Json.Int(o, "brk"));
                if (Json.Int(o, "lbrk") > 0) nudLong.Value = Math.Min(999, Json.Int(o, "lbrk"));
                if (Has(o, "rounds")) nudRounds.Value = Math.Max(0, Math.Min(999, Json.Int(o, "rounds")));
                if (Json.Str(o, "process") != "") cmbProc.Text = Json.Str(o, "process");
                cmbCommand.Text = Json.Str(o, "command");
                chkSound.Checked = BoolOr(o, "sound", "tts", true); chkBeep.Checked = Json.Bool(o, "beep");
                chkTray.Checked = Json.Bool(o, "tray"); chkPopup.Checked = Json.Bool(o, "popup");
                var m = Json.Obj(o, "mini");
                if (m != null) MiniPos = new Point(Json.Int(m, "x"), Json.Int(m, "y"));
                if (Has(o, "updates")) chkUpdates.Checked = Json.Bool(o, "updates");
                Loading = true;
                if (Has(o, "game")) chkGame.Checked = Json.Bool(o, "game");
                if (Has(o, "awake")) chkAwake.Checked = Json.Bool(o, "awake");
                if (Has(o, "wake")) chkWake.Checked = Json.Bool(o, "wake");
                if (Has(o, "volume")) trkVolume.Value = Math.Max(0, Math.Min(100, Json.Int(o, "volume")));
                int v = Json.Int(o, "miniSize", -1);
                if (v >= 0 && v <= 2) cmbMiniSize.SelectedIndex = v;
                if (Has(o, "miniOpacity")) trkOpacity.Value = Math.Max(40, Math.Min(100, Json.Int(o, "miniOpacity")));
                if (Has(o, "lid")) chkLid.Checked = Json.Bool(o, "lid");
                if (Has(o, "autoTheme")) chkAutoTheme.Checked = Json.Bool(o, "autoTheme");
                if (Has(o, "phoneTopic")) txtTopic.Text = Json.Str(o, "phoneTopic");
                if (Has(o, "phone")) chkPhone.Checked = Json.Bool(o, "phone");
                if (Has(o, "lidRestore")) LidRestore = Json.Str(o, "lidRestore");
                if (LidRestore != "" && State == "idle") SetLid(false);   // Timer was closed while the lid setting was changed
                {
                    // Window size and font (Settings > Appearance)
                    int pct = Json.Int(o, "uiSize", 100), pt = Json.Int(o, "fontPt", 9);
                    string fn = Json.Str(o, "font");
                    int si = Array.IndexOf(UiScales, UiScales.OrderBy(k => Math.Abs(k * 100 - pct)).First());
                    int pi = Array.IndexOf(FontSizes, pt); if (pi < 0) pi = 1;
                    int fi = fn == "" ? 0 : cmbFont.Items.IndexOf(fn); if (fi < 0) { fi = 0; fn = ""; }
                    cmbUiSize.SelectedIndex = si; cmbFont.SelectedIndex = fi; cmbFontSize.SelectedIndex = pi;
                    ApplyLook(Math.Max(MinScale, Math.Min(MaxScale, pct / 100f)), fn, FontSizes[pi]);   // the exact size (dragged ones too)
                }
                if (Has(o, "clickThrough")) chkClickThrough.Checked = Json.Bool(o, "clickThrough");
                if (Has(o, "days")) SetClockDays(Json.Str(o, "days"));
                if (Json.Int(o, "idleMin") != 0) nudIdleMin.Value = Math.Max(1, Math.Min(1440, Json.Int(o, "idleMin")));
                if (Json.Int(o, "netKb") != 0) nudNetKb.Value = Math.Max(1, Math.Min(100000, Json.Int(o, "netKb")));
                if (Has(o, "soundFile")) SoundFile = Json.Str(o, "soundFile");
                v = Json.Int(o, "melody", -1);
                if (v >= 0 && v <= 3) cmbMelody.SelectedIndex = v;
                if (Has(o, "hotkeys")) chkHotkeys.Checked = Json.Bool(o, "hotkeys");
                v = Json.Int(o, "chartDays", -1);
                if (v >= 0 && v <= 1) cmbChart.SelectedIndex = v;
                if (Json.Str(o, "skipVersion") != "") SkipVersion = Json.Str(o, "skipVersion");
                if (Has(o, "askInstalled")) AskInstalled = Json.Bool(o, "askInstalled");
                if (Has(o, "oldDataAsked")) OldDataAsked = Json.Bool(o, "oldDataAsked");
                if (Has(o, "extras")) ImportExtras(Json.List(o, "extras"));
                if (Has(o, "top")) { chkTop.Checked = Json.Bool(o, "top"); TopMost = chkTop.Checked; }
                if (Has(o, "repeatAlarm")) chkRepeat.Checked = Json.Bool(o, "repeatAlarm");
                if (Has(o, "warnMin")) nudWarn.Value = Math.Max(0, Math.Min(120, Json.Int(o, "warnMin")));
                if (Has(o, "snoozeMin")) nudSnooze.Value = Math.Max(0, Math.Min(120, Json.Int(o, "snoozeMin")));
                if (Has(o, "askCancel")) chkAskCancel.Checked = Json.Bool(o, "askCancel");
                if (Has(o, "closeToTray")) chkCloseTray.Checked = Json.Bool(o, "closeToTray");
                if (Has(o, "goalMin")) nudGoal.Value = Math.Max(0, Math.Min(1440, Json.Int(o, "goalMin")));
                Loading = false;
                v = Json.Int(o, "statsPeriod", -1);
                if (v >= 0 && v <= 3) { Loading = true; cmbPeriod.SelectedIndex = v; Loading = false; }
            }
            catch (Exception e)
            {
                Loading = false;
                Log.Write("ERROR", "SETTINGS", "Some settings could not be used", Log.Error(e));
            }
        }

        public void RequestSave()
        {
            // Saves half a second after the last change, so typing does not write the file on every key
            if (Loading || saveTimer == null) return;
            saveTimer.Stop();
            saveTimer.Start();
        }

        public void RestoreSettings()
        {
            if (State != "idle") { ShowInfo(T("stopFirst")); return; }
            if (!File.Exists(SettingsBak)) { ShowInfo(T("noBackup")); return; }
            if (!AskYesNo(T("restoreQ"))) return;
            Log.Write("INFO", "TOOLS", "Previous settings restored from timer.json.bak");
            UseSettings(ReadSettingsFile(SettingsBak));
            SaveSettings();
            tabs.SelectedTab = tabTimer;
            lblStatus.Text = T("restored");
        }

        // ============================================================
        //  Timer logic
        // ============================================================
        public void SetTaskbarProgress(int state, double done, double total)
        {
            try
            {
                ulong d = (ulong)Math.Max(0, Math.Round(done));
                ulong t = (ulong)Math.Max(1, Math.Round(total));
                Native.Progress(Handle, state, d, t);
            }
            catch { }
        }

        public void SetTimeText(string text, Color color)
        {
            lblTime.Text = text;
            lblTime.ForeColor = color;
            heroBar.Value = TimerFraction();
            if (mini.Visible) { miniTime.Text = text; UpdateMiniInfo(); }
            UpdateFullScreen(text, color);
        }

        public double TimerFraction()
        {
            // How much of a Countdown, At a time or Pomodoro phase is done (-1 = nothing to show)
            if (State == "idle" || (RunMode != "COUNTDOWN" && RunMode != "CLOCK" && RunMode != "POMODORO") || Total <= 0) return -1;
            double left = State == "paused" ? PauseLeft.TotalSeconds : (EndTime - DateTime.Now).TotalSeconds;
            return Math.Max(0.0, Math.Min(1.0, (Total - left) / Total));
        }

        public void UpdateMiniInfo()
        {
            // Mini timer: what runs (medium and large size) and a thin bar that fills up
            if (!mini.Visible) return;
            bool showInfo = cmbMiniSize.SelectedIndex >= 1 && State != "idle";
            miniInfo.Visible = showInfo;
            if (showInfo && miniInfo.Text != lblStatus.Text) miniInfo.Text = lblStatus.Text;
            double frac = TimerFraction();
            miniBar.Visible = frac >= 0;
            if (frac >= 0) miniFill.Width = (int)(miniBar.ClientSize.Width * frac);
        }

        public void UpdateButtons()
        {
            bool running = State != "idle";
            string mode = running ? RunMode : GetMode();
            bool canPause = running && (mode == "COUNTDOWN" || mode == "POMODORO" || mode == "STOPWATCH");
            btnPause.Enabled = canPause; menuPause.Enabled = canPause; miniPause.Enabled = canPause;
            string pauseText = State == "paused" ? T("resume") : T("pause");
            btnPause.Text = pauseText; menuPause.Text = pauseText; miniPause.Text = pauseText;
            bool canAdd = running && (mode == "COUNTDOWN" || mode == "POMODORO");
            btnAddMin.Visible = canAdd;
            menuAdd.Enabled = canAdd; menuSub.Enabled = canAdd; miniAdd.Enabled = canAdd;
            btnLap.Enabled = running && mode == "STOPWATCH";
            btnLap.Visible = mode == "STOPWATCH";
            btnCancel.Enabled = running;
            btnCancel.Text = mode == "STOPWATCH" ? T("stop") : T("cancel");
            menuCancel.Enabled = running;
            menuStart.Enabled = !running;
            miniCancel.Enabled = running;
            SetStartStyle();
            UpdateThumbButtons();
        }

        public string LidRestore = "";   // the lid action before Timer changed it ("scheme|ac|dc"), put back when the timer ends

        // Settings > Laptop lid: closing the lid does nothing while a timer runs, then Windows' own setting comes back
        public void SetLid(bool on)
        {
            on = on && chkLid.Checked && Native.HasLid();
            if (on == (LidRestore != "")) return;
            try
            {
                if (on)
                {
                    string old = Native.ReadLid();
                    if (old == null) { Log.Write("WARN", "APP", "Lid setting could not be read"); return; }
                    var p = old.Split('|');
                    LidRestore = old;
                    if (!Loading) SaveSettings();   // put back even if Timer is closed in a hard way
                    uint r = Native.WriteLid(p[0] + "|0|0");
                    Log.Write(r == 0 ? "INFO" : "WARN", "APP", "Closing the lid does nothing while the timer runs", new LD { { "before_ac", p[1] }, { "before_dc", p[2] }, { "error", r } });
                    if (r != 0) { LidRestore = ""; if (!Loading) SaveSettings(); }
                }
                else
                {
                    uint r = Native.WriteLid(LidRestore);
                    Log.Write(r == 0 ? "INFO" : "WARN", "APP", "Lid setting of Windows put back", new LD { { "value", LidRestore }, { "error", r } });
                    LidRestore = "";
                    if (!Loading && !Deleted) SaveSettings();
                }
            }
            catch (Exception e) { Log.Write("WARN", "APP", "Lid setting failed", Log.Error(e)); }
        }

        public void SetKeepAwake(bool on)
        {
            SetLid(on || Extras.Count > 0);
            // The PC does not go to sleep while a timer runs (Settings > Keep the PC awake)
            bool want = (on || Extras.Count > 0) && chkAwake.Checked;
            if (want == AwakeOn) return;
            bool ok = false;
            try { ok = Native.KeepAwake(want); } catch { }
            AwakeOn = want;
            Log.Write(ok ? "INFO" : "WARN", "APP", want ? "PC kept awake while the timer runs" : "PC may sleep again", new LD { { "ok", ok } });
        }

        public void UpdateWakeTimer()
        {
            // Windows wakes the PC from sleep when the time is up (Settings > Wake the PC)
            bool timed = State == "running" && (RunMode == "COUNTDOWN" || RunMode == "CLOCK" || RunMode == "POMODORO");
            if (timed && chkWake.Checked)
            {
                if (WakeAt == EndTime) return;
                int code = -1;
                try { code = Native.SetWake(EndTime); } catch { }
                WakeAt = EndTime;
                if (code == 0) Log.Write("INFO", "APP", "Wake timer set", new LD { { "at", EndTime } });
                else if (code == 50)
                {
                    // Said once per start; after that only as a detail
                    Log.Write(WakeWarned ? "DEBUG" : "WARN", "APP", "This PC cannot wake from sleep by a timer", new LD { { "at", EndTime }, { "code", code } });
                    WakeWarned = true;
                }
                else Log.Write("WARN", "APP", "Wake timer could not be set", new LD { { "at", EndTime }, { "code", code } });
            }
            else if (WakeAt != DateTime.MinValue)
            {
                try { Native.CancelWake(); } catch { }
                WakeAt = DateTime.MinValue;
                Log.Write("DEBUG", "APP", "Wake timer removed");
            }
        }

        public void ResetEndTimer()
        {
            if (endTimer != null) endTimer.Stop();
            EndArmed = false;
        }

        public void SetRunning(bool running)
        {
            foreach (Control c in new Control[] { grpMode, cmbCommand, btnHelper, grpProfile, chkSound, chkBeep, chkTray, chkPopup }) c.Enabled = !running;
            btnStart.Enabled = !running;
            SetKeepAwake(running);
            if (!running)
            {
                EndedAt = DateTime.Now;
                ResetEndTimer();
                UpdateWakeTimer();
                UpdateModePanels();
                tray.Text = "Timer " + Version;
                Text = "Timer " + Version + " by CanOnder";
                lblTime.ForeColor = Pal.Accent;
                heroBar.Value = -1;
                SetTaskbarProgress(0, 0, 1);
            }
            UpdateButtons();
        }

        public void StartPhase(int seconds, string label)
        {
            Total = seconds;
            PhaseStart = DateTime.Now;
            EndTime = PhaseStart.AddSeconds(seconds);
            Log.Write("DEBUG", "TIMER", "Phase started", new LD { { "run", RunId }, { "mode", RunMode }, { "phase", Phase }, { "seconds", seconds }, { "ends", EndTime }, { "label", label } });
            State = "running";
            WarnDone = false;
            lblStatus.Text = label;
            ResetEndTimer();
            SetRunning(true);
            UpdateWakeTimer();
            UpdateDisplay();
        }

        string PomodoroLabel(string whatKey)
        {
            string of = (int)nudRounds.Value > 0 ? "/" + (int)nudRounds.Value : "";
            return TF("pomoLabel", T(whatKey), Round + of, Done);
        }

        public void SetClockDays(string text)
        {
            var want = (text ?? "").Split(',').Where(s => Regex.IsMatch(s, @"^\d$")).Select(int.Parse).ToList();
            foreach (var db in DayBoxes) db.Checked = want.Contains((int)db.Tag);
        }

        public List<int> GetClockDays() { return DayBoxes.Where(d => d.Checked).Select(d => (int)d.Tag).ToList(); }

        public int GetStartSeconds()
        {
            if (GetMode() == "CLOCK")
            {
                DateTime now = DateTime.Now;
                DateTime target = Core.GetNextClockTime(now, dtClock.Value.Hour, dtClock.Value.Minute, GetClockDays());
                return (int)Math.Ceiling((target - now).TotalSeconds);
            }
            return GetCountdownSeconds();
        }

        LD StartData(string mode)
        {
            // Everything about a timer that starts, for the log
            var d = new LD { { "run", RunId }, { "mode", mode }, { "profile", RunProfile } };
            if (mode != "POMODORO" && mode != "STOPWATCH")
            {
                string cmd = cmbCommand.Text.Trim();
                var parts = Core.SplitCommands(cmd);
                d.Add("command", cmd); d.Add("parts", parts.Count); d.Add("loop", parts.Any(IsLoop));
            }
            d.Add("sound", chkSound.Checked); d.Add("red_last10", chkBeep.Checked); d.Add("tray", chkTray.Checked); d.Add("popup", chkPopup.Checked);
            d.Add("game_mode", chkGame.Checked);
            return d;
        }

        public void TimerLog(string message, LD data = null)
        {
            // Timer results and steps (Statistics read DONE, PROC, POMO WORK, SWATCH and CANCEL)
            if (data == null) data = new LD();
            if (!data.Has("run"))
            {
                var d2 = new LD { { "run", RunId } };
                if (RunProfile != "") d2.Add("profile", RunProfile);
                d2.AddRange(data);
                data = d2;
            }
            Log.Write("INFO", "TIMER", message, data);
        }

        public void StartTimer()
        {
            string mode = GetMode();
            RunId++;
            LoopCount = 0;
            RunProfile = cmbProfile.SelectedIndex > 0 ? (string)cmbProfile.SelectedItem : "";
            Log.Write("DEBUG", "TIMER", "Start pressed", new LD { { "run", RunId }, { "mode", mode } });
            switch (mode)
            {
                case "POMODORO":
                    {
                        SaveSettings(true);
                        RunMode = mode;
                        Phase = "work"; Round = 1; Done = 0;
                        var d = StartData(mode);
                        d.Add("work_min", (int)nudWork.Value); d.Add("break_min", (int)nudBreak.Value); d.Add("long_min", (int)nudLong.Value); d.Add("rounds", (int)nudRounds.Value);
                        TimerLog(string.Format("POMODORO start: {0}/{1}/{2} min, rounds: {3}", nudWork.Value, nudBreak.Value, nudLong.Value, nudRounds.Value), d);
                        StartPhase((int)nudWork.Value * 60, PomodoroLabel("pomoWork"));
                        break;
                    }
                case "STOPWATCH":
                    SaveSettings();
                    RunMode = mode;
                    SwAccum = TimeSpan.Zero;
                    SwStart = DateTime.Now;
                    LapLast = TimeSpan.Zero;
                    LapCount = 0;
                    lstLaps.Items.Clear();
                    lstLaps.Visible = false;
                    lblLapHint.Visible = true;
                    State = "running";
                    lblStatus.Text = T("swRunning");
                    TimerLog("STOPWATCH start", new LD { { "started", SwStart } });
                    SetRunning(true);
                    SetTaskbarProgress(0, 0, 1);
                    break;
                case "PROCESS":
                case "PSTART":
                    {
                        string name = Regex.Replace(cmbProc.Text.Trim(), @"\.exe$", "", RegexOptions.IgnoreCase);
                        if (name == "") { Log.Write("INFO", "TIMER", "Not started: no program name"); ShowInfo(T("procEnter")); return; }
                        var found = WatchedProcesses(name);
                        if (mode == "PROCESS" && found.Count == 0)
                        {
                            Log.Write("INFO", "TIMER", "Not started: program is not running", new LD { { "name", name } });
                            ShowInfo(TF("procNotRunning", name)); return;
                        }
                        SaveSettings(true);
                        // PSTART: copies that already run do not count, Timer waits for a new one
                        ProcKnown = new HashSet<int>(found.Select(p => p.Id));
                        RunMode = mode;
                        ProcName = name;
                        ProcSince = DateTime.Now;
                        ProcCheck = DateTime.Now;
                        State = "running";
                        lblStatus.Text = TF(mode == "PSTART" ? "procStartWaiting" : "procWaiting", name);
                        var d = StartData(mode);
                        d.Add("process", name); d.Add("pids", ProcKnown.ToList());
                        TimerLog(string.Format("START  {0} {1}, command: {2}", mode, name, cmbCommand.Text), d);
                        SetRunning(true);
                        SetTaskbarProgress(1, 0, 1);
                        break;
                    }
                case "IDLE":
                case "NETIDLE":
                    {
                        SaveSettings(true);
                        RunMode = mode;
                        IdleNeed = (int)nudIdleMin.Value * 60;
                        ProcSince = DateTime.Now;
                        ProcCheck = DateTime.Now;
                        NetQuietSince = DateTime.Now;
                        NetLastBytes = -1;
                        State = "running";
                        lblStatus.Text = TF(mode == "NETIDLE" ? "netWaiting" : "idleWaiting", (int)nudIdleMin.Value);
                        var d = StartData(mode);
                        d.Add("minutes", (int)nudIdleMin.Value);
                        if (mode == "NETIDLE") d.Add("below_kb_s", (int)nudNetKb.Value);
                        TimerLog(string.Format("START  {0} {1} min, command: {2}", mode, nudIdleMin.Value, cmbCommand.Text), d);
                        SetRunning(true);
                        SetTaskbarProgress(2, 0, IdleNeed);
                        break;
                    }
                default:
                    {
                        int secs = GetStartSeconds();
                        if (secs <= 0) { Log.Write("INFO", "TIMER", "Not started: no time set", new LD { { "mode", mode } }); ShowInfo(T("needTime")); return; }
                        SaveSettings(true);
                        RunMode = mode;
                        Phase = "normal";
                        string label = T("countdownLabel");
                        ClockText = dtClock.Value.ToString("HH:mm", Core.Inv);
                        if (mode == "CLOCK") label = TF("untilLabel", ClockText);
                        if (cmbProfile.SelectedIndex > 0) label = (string)cmbProfile.SelectedItem + " - " + label;
                        var d = StartData(mode);
                        d.Add("seconds", secs); d.Add("ends", DateTime.Now.AddSeconds(secs));
                        if (mode == "CLOCK") d.Add("clock", ClockText);
                        TimerLog(string.Format("START  {0} {1} s, command: {2}", mode, secs, cmbCommand.Text), d);
                        StartPhase(secs, label);
                        break;
                    }
            }
        }

        public void SwitchPause()
        {
            if (!btnPause.Enabled) return;
            if (RunMode == "STOPWATCH")
            {
                if (State == "running")
                {
                    SwAccum = SwAccum + (DateTime.Now - SwStart);
                    State = "paused";
                    SetTimeText(Core.FormatSpan(SwAccum), Pal.Pause);
                    TimerLog("PAUSE  STOPWATCH", new LD { { "elapsed_s", SwAccum } });
                }
                else
                {
                    SwStart = DateTime.Now;
                    State = "running";
                    TimerLog("RESUME STOPWATCH", new LD { { "elapsed_s", SwAccum } });
                }
                UpdateButtons();
                return;
            }
            if (State == "running")
            {
                PauseLeft = EndTime - DateTime.Now;
                State = "paused";
                // Show the exact time left now, not the value of the last tick
                SetTimeText(Core.FormatSeconds((int)Math.Ceiling(PauseLeft.TotalSeconds)), Pal.Pause);
                lblStatus.Text = T("paused") + " - " + lblStatus.Text;
                Text = "Timer (" + T("paused") + ")";
                SetTaskbarProgress(8, Total - PauseLeft.TotalSeconds, Total);
                TimerLog("PAUSE  " + RunMode, new LD { { "phase", Phase }, { "left_s", PauseLeft }, { "total_s", Total } });
                ResetEndTimer();
                UpdateWakeTimer();
            }
            else if (State == "paused")
            {
                EndTime = DateTime.Now.Add(PauseLeft);
                State = "running";
                TimerLog("RESUME " + RunMode, new LD { { "phase", Phase }, { "left_s", PauseLeft }, { "ends", EndTime } });
                UpdateWakeTimer();
                string prefix = T("paused") + " - ";
                if (lblStatus.Text.StartsWith(prefix)) lblStatus.Text = lblStatus.Text.Substring(prefix.Length);
                UpdateDisplay();
            }
            UpdateButtons();
        }

        public void AddTimerTime(int seconds)
        {
            // +1 / -1 minute while a Countdown or Pomodoro runs (keys + and -, tray and mini menus)
            if (State == "idle" || (RunMode != "COUNTDOWN" && RunMode != "POMODORO")) return;
            if (State == "paused")
            {
                double nw = PauseLeft.TotalSeconds + seconds;
                if (nw < 1) return;
                PauseLeft = TimeSpan.FromSeconds(nw);
                SetTimeText(Core.FormatSeconds((int)Math.Ceiling(nw)), Pal.Pause);
            }
            else
            {
                if ((EndTime - DateTime.Now).TotalSeconds + seconds < 1) return;
                EndTime = EndTime.AddSeconds(seconds);
            }
            Total = Math.Max(1, Total + seconds);
            WarnDone = false;
            TimerLog(string.Format("TIME   {0}{1}", seconds >= 0 ? "+" : "", seconds), new LD { { "mode", RunMode }, { "phase", Phase }, { "total_s", Total }, { "ends", EndTime } });
            if (State == "running")
            {
                ResetEndTimer();
                UpdateWakeTimer();
                UpdateDisplay();
            }
        }

        public TimeSpan StopwatchElapsed() { return State == "running" ? SwAccum + (DateTime.Now - SwStart) : SwAccum; }

        public void AddLap()
        {
            if (RunMode != "STOPWATCH" || State == "idle") return;
            TimeSpan now = StopwatchElapsed();
            LapCount++;
            TimeSpan split = now - LapLast;
            LapLast = now;
            lstLaps.Items.Insert(0, TF("lapItem", LapCount, Core.FormatSpan(now), Core.FormatSpan(split)));
            TimerLog("LAP    " + LapCount, new LD { { "total_s", now }, { "lap_s", split } });
            lblLapHint.Visible = false;
            lstLaps.Visible = true;
        }

        public void StopTimer()
        {
            if (State == "idle") return;
            if (RunMode == "STOPWATCH")
            {
                TimeSpan el = StopwatchElapsed();
                State = "idle";
                TimerLog("SWATCH " + (int)el.TotalSeconds, new LD { { "elapsed_s", el }, { "laps", LapCount } });
                SetTimeText(Core.FormatSpan(el), Pal.Accent);
                lblStatus.Text = TF("swStopped", Core.FormatSpan(el));
                SetRunning(false);
                return;
            }
            if (chkAskCancel.Checked && !AskYesNo(T("cancelQ"))) { Log.Write("DEBUG", "TIMER", "Cancel asked, user said no", new LD { { "run", RunId } }); return; }
            TimeSpan left = State == "paused" ? PauseLeft : EndTime - DateTime.Now;
            State = "idle";
            if (RunMode == "POMODORO") TimerLog("POMODORO cancelled after " + Done + " work rounds", new LD { { "phase", Phase }, { "round", Round } });
            var cd = new LD { { "mode", RunMode }, { "reason", "user" } };
            if (RunMode == "PROCESS" || RunMode == "PSTART" || RunMode == "IDLE" || RunMode == "NETIDLE") { cd.Add("waited_s", DateTime.Now - ProcSince); cd.Add("process", ProcName); }
            else { cd.Add("left_s", left); cd.Add("total_s", Total); cd.Add("loops", LoopCount); }
            TimerLog("CANCEL", cd);
            lblStatus.Text = T("cancelled");
            SetTimeText("00:00", Pal.Accent);
            SetRunning(false);
        }

        void CompleteCommand()
        {
            // Common end for Countdown, At a time and When a program closes.
            string cmd = cmbCommand.Text.Trim();
            var parts = Core.SplitCommands(cmd);
            bool isMsg = parts.Any(IsMsg);
            bool runs = parts.Any(p => !IsMsg(p) && !IsSpeak(p) && !IsLoop(p));
            // LOOP can stand alone or with other commands (they run, then the timer starts again)
            bool loop = parts.Any(IsLoop) && !new[] { "PROCESS", "PSTART", "IDLE", "NETIDLE" }.Contains(RunMode);
            int mins = IdleNeed / 60;
            string text;
            switch (RunMode)
            {
                case "IDLE": text = runs ? TF("endIdleCmd", mins) : TF("endIdleNo", mins); break;
                case "NETIDLE": text = runs ? TF("endNetCmd", mins) : TF("endNetNo", mins); break;
                case "PSTART": text = runs ? TF("endPStartCmd", ProcName) : TF("endPStartNo", ProcName); break;
                case "CLOCK": text = runs ? TF("endClockCmd", ClockText) : TF("endClockNo", ClockText); break;
                case "PROCESS": text = runs ? TF("endProcCmd", ProcName) : TF("endProcNo", ProcName); break;
                default: text = runs ? T("endTimeCmd") : T("endTimeNo"); break;
            }
            if (loop) text = T("endLoop");
            Log.Write("DEBUG", "TIMER", "Timer end", new LD { { "run", RunId }, { "mode", RunMode }, { "parts", parts.Count }, { "message", isMsg },
                { "windows_commands", runs }, { "loop", loop }, { "popup", chkPopup.Checked }, { "text", text } });
            PlayAlarm(!loop && (chkPopup.Checked || isMsg));
            if (!loop) NotifyPhone(isMsg ? MsgOf(cmd, text) : text);
            if (chkPopup.Checked && !isMsg) ShowPopup(text, "Timer", !loop, cmd);
            else if (!chkPopup.Checked) ShowBalloon(text);
            if (cmd != "") TimerLog("RUN    " + cmd, new LD { { "parts", parts.Count }, { "loop", loop } });
            if (loop)
            {
                string label = lblStatus.Text;
                RunCommand(cmd);
                LoopCount++;
                int next = GetStartSeconds();
                TimerLog(string.Format("LOOP   {0} {1}", RunMode, next), new LD { { "loop", LoopCount }, { "next_s", next } });
                StartPhase(next, label);
                return;
            }
            RunCommand(cmd);
            lblStatus.Text = text;
            SetRunning(false);
            if (!Visible && !mini.Visible)
            {
                // In game mode the mini timer shows instead, without leaving the game
                if (TestGameMode("timer finished, window hidden")) ShowMini(true); else ShowMainWindow();
            }
        }

        void CompletePhase()
        {
            State = "idle";
            DateTime now = DateTime.Now;
            var timing = new LD { { "planned_s", Total }, { "actual_s", now - PhaseStart }, { "late_ms", (int)(now - EndTime).TotalMilliseconds } };
            if (RunMode != "POMODORO")
            {
                timing.Add("loops", LoopCount);
                TimerLog(string.Format("DONE   {0} {1}", RunMode, Total), timing);
                SetTimeText("00:00", Pal.Accent);
                CompleteCommand();
                return;
            }
            if (Phase == "work")
            {
                Done++;
                timing.Add("round", Round); timing.Add("done", Done);
                TimerLog("POMO   WORK " + Total, timing);
                int rounds = (int)nudRounds.Value;
                if (rounds > 0 && Done >= rounds)
                {
                    TimerLog("POMODORO finished: " + Done + " work rounds", new LD { { "rounds", rounds } });
                    PlayAlarm(true);
                    NotifyPhone(TF("pomoFinished", Done));
                    ShowPopup(TF("pomoFinished", Done), "Pomodoro");
                    lblStatus.Text = TF("pomoFinished", Done);
                    SetTimeText("00:00", Pal.Accent);
                    SetRunning(false);
                    return;
                }
                Phase = "break";
                TimerLog("PHASE  " + (Done % 4 == 0 ? "LONG BREAK" : "BREAK"), new LD { { "after_work_rounds", Done } });
                if (Done % 4 == 0)
                {
                    PlayAlarm(); ShowPopup(T("pomoLongMsg"), "Pomodoro");
                    StartPhase((int)nudLong.Value * 60, PomodoroLabel("pomoLong"));
                }
                else
                {
                    PlayAlarm(); ShowPopup(T("pomoShort"), "Pomodoro");
                    StartPhase((int)nudBreak.Value * 60, PomodoroLabel("pomoBreak"));
                }
            }
            else
            {
                timing.Add("round", Round);
                TimerLog("PHASE  BREAK END " + Total, timing);
                Phase = "work";
                Round++;
                PlayAlarm(); ShowPopup(T("breakOver"), "Pomodoro");
                StartPhase((int)nudWork.Value * 60, PomodoroLabel("pomoWork"));
            }
        }

        static string Cut63(string t) { return t.Length > 63 ? t.Substring(0, 63) : t; }

        public void UpdateDisplay()
        {
            if (State != "running") return;

            if (RunMode == "STOPWATCH")
            {
                string sw = Core.FormatSpan(StopwatchElapsed());
                SetTimeText(sw, Pal.Accent);
                Text = "Timer (" + sw + ")";
                tray.Text = "Timer " + sw;
                return;
            }

            if (RunMode == "IDLE" || RunMode == "NETIDLE")
            {
                if ((DateTime.Now - ProcCheck).TotalSeconds >= 1)
                {
                    ProcCheck = DateTime.Now;
                    double quiet = QuietSeconds();
                    SetTimeText(Core.FormatSeconds(Math.Max(0, IdleNeed - (int)quiet)), Pal.Accent);
                    SetTaskbarProgress(2, Math.Min(quiet, IdleNeed), IdleNeed);
                    if (quiet >= IdleNeed)
                    {
                        State = "idle";
                        TimeSpan el = DateTime.Now - ProcSince;
                        string kind = RunMode == "NETIDLE" ? "NETIDLE" : "IDLE   ";
                        var nd = new LD { { "waited_s", el }, { "needed_s", IdleNeed } };
                        if (RunMode == "NETIDLE") nd.Add("kb_s", Math.Round(NetRate / 1024, 1));
                        TimerLog(kind + " " + (int)el.TotalSeconds, nd);
                        CompleteCommand();
                    }
                }
                return;
            }

            if (RunMode == "PROCESS" || RunMode == "PSTART")
            {
                TimeSpan el = DateTime.Now - ProcSince;
                string pt = Core.FormatSeconds((int)el.TotalSeconds);
                SetTimeText(pt, Pal.Accent);
                Text = "Timer (" + pt + ")";
                tray.Text = Cut63("Timer - " + lblStatus.Text);
                if ((DateTime.Now - ProcCheck).TotalSeconds >= 1)
                {
                    ProcCheck = DateTime.Now;
                    var now = WatchedProcesses(ProcName);
                    if (RunMode == "PROCESS" && now.Count == 0)
                    {
                        State = "idle";
                        TimerLog(string.Format("PROC   {0} {1}", ProcName, (int)el.TotalSeconds), new LD { { "waited_s", el }, { "process", ProcName } });
                        CompleteCommand();
                    }
                    else if (RunMode == "PSTART")
                    {
                        var nw = now.Where(p => !ProcKnown.Contains(p.Id)).ToList();
                        if (nw.Count > 0)
                        {
                            State = "idle";
                            var paths = new List<string>();
                            foreach (var fp in nw) { try { string f = fp.MainModule.FileName; if (!string.IsNullOrEmpty(f)) paths.Add(f); } catch { } }
                            TimerLog(string.Format("PSTART {0} {1}", ProcName, (int)el.TotalSeconds), new LD { { "waited_s", el }, { "process", ProcName }, { "pids", nw.Select(p => p.Id).ToList() }, { "paths", paths } });
                            CompleteCommand();
                        }
                    }
                }
                return;
            }

            double msLeft = (EndTime - DateTime.Now).TotalMilliseconds;
            int secs = (int)Math.Ceiling(msLeft / 1000);
            // A few milliseconds early counts as the end (the clock ticks in about 15 ms steps)
            if (secs < 0 || msLeft <= 15) secs = 0;
            // The last second: a one-shot timer fires at the exact end, not up to 100 ms later
            if (secs > 0 && msLeft <= 1100 && !EndArmed)
            {
                endTimer.Interval = Math.Max(1, (int)msLeft);
                endTimer.Start();
                EndArmed = true;
            }
            // Settings > Warn before the end: one notification this many minutes before the end
            int warn = (int)nudWarn.Value * 60;
            if (!WarnDone && warn > 0 && Total > warn && msLeft > 0 && msLeft <= warn * 1000.0)
            {
                WarnDone = true;
                Log.Write("INFO", "TIMER", "Warning before the end", new LD { { "run", RunId }, { "minutes", (int)nudWarn.Value }, { "left_s", Math.Round(msLeft / 1000, 1) } });
                ShowBalloon(TF("warnLeft", (int)nudWarn.Value, lblStatus.Text));
                SystemSounds.Asterisk.Play();
            }
            string text = Core.FormatSeconds(secs);
            Color color = Pal.Accent;
            // Last 10 seconds: red time
            if (secs <= 10 && chkBeep.Checked) color = Pal.Warn;
            SetTimeText(text, color);
            Text = "Timer (" + text + ")";
            tray.Text = Cut63("Timer " + text + " - " + lblStatus.Text);
            SetTaskbarProgress(2, Total - msLeft / 1000, Total);
            if (secs <= 0) CompletePhase();
        }

        public void ShowMainWindow()
        {
            Log.Write("DEBUG", "UI", "Main window shown", new LD { { "was_visible", Visible }, { "mini_visible", mini.Visible } });
            if (mini.Visible) mini.Hide();
            Show();
            WindowState = FormWindowState.Normal;
            Activate();
        }

        // ============================================================
        //  Mode panels, watched programs, idle and network
        // ============================================================
        public void UpdateModePanels()
        {
            string mode = GetMode();
            pnlCountdown.Visible = mode == "COUNTDOWN";
            pnlClock.Visible = mode == "CLOCK";
            pnlPomo.Visible = mode == "POMODORO";
            pnlStopwatch.Visible = mode == "STOPWATCH";
            pnlProcess.Visible = mode == "PROCESS" || mode == "PSTART";
            lblProcHint.Text = mode == "PSTART" ? T("procStartHint") : T("procHint");
            pnlIdle.Visible = mode == "IDLE" || mode == "NETIDLE";
            lblNetKb.Visible = mode == "NETIDLE"; nudNetKb.Visible = mode == "NETIDLE";
            lblIdleHint.Text = mode == "NETIDLE" ? T("netHint") : T("idleHint");
            bool usesCommand = mode != "POMODORO" && mode != "STOPWATCH";
            if (State == "idle")
            {
                cmbCommand.Enabled = usesCommand;
                btnHelper.Enabled = usesCommand;
            }
            UpdateButtons();
        }

        static long NetBytes()
        {
            // Bytes received by all network adapters that are up (not the loopback one)
            long sum = 0;
            foreach (var n in NetworkInterface.GetAllNetworkInterfaces())
            {
                if (n.OperationalStatus != OperationalStatus.Up || n.NetworkInterfaceType == NetworkInterfaceType.Loopback) continue;
                try { sum += n.GetIPv4Statistics().BytesReceived; } catch { }
            }
            return sum;
        }

        double QuietSeconds()
        {
            // IDLE: seconds without mouse or keyboard. NETIDLE: seconds the network was below the limit.
            if (RunMode == "IDLE") return Native.IdleSeconds();
            DateTime now = DateTime.Now;
            long bytes = NetBytes();
            if (NetLastBytes >= 0)
            {
                double sec = (now - NetLastTime).TotalSeconds;
                if (sec > 0) NetRate = Math.Max(0, (bytes - NetLastBytes) / sec);
                if (NetRate > (int)nudNetKb.Value * 1024.0) NetQuietSince = now;
            }
            NetLastBytes = bytes;
            NetLastTime = now;
            return (now - NetQuietSince).TotalSeconds;
        }

        static List<Process> WatchedProcesses(string name)
        {
            // Running programs with this name, but never this Timer window itself
            int me = Process.GetCurrentProcess().Id;
            return Process.GetProcessesByName(name).Where(p => p.Id != me).ToList();
        }

        static List<string> WindowProgramNames(bool notMe)
        {
            int me = Process.GetCurrentProcess().Id;
            var names = new SortedSet<string>(StringComparer.OrdinalIgnoreCase);
            foreach (var p in Process.GetProcesses())
            {
                try { if ((!notMe || p.Id != me) && !string.IsNullOrEmpty(p.MainWindowTitle)) names.Add(p.ProcessName); } catch { }
            }
            return names.ToList();
        }

        public void UpdateProcessList()
        {
            string current = cmbProc.Text;
            cmbProc.Items.Clear();
            cmbProc.Items.AddRange(WindowProgramNames(true).Cast<object>().ToArray());
            cmbProc.Text = current;
        }

        // ============================================================
        //  Mini mode
        // ============================================================
        public void SetMiniStyle()
        {
            // Size, opacity, color and click-through from Settings > Mini mode
            int[][] sizes = { new[] { 130, 44, 16 }, new[] { 190, 62, 24 }, new[] { 260, 84, 34 } };
            int[] z = sizes[Math.Max(0, Math.Min(2, cmbMiniSize.SelectedIndex))];
            mini.Size = new Size(S(z[0]), S(z[1]));
            miniTime.Font = new Font("Consolas", z[2], FontStyle.Bold);
            miniTime.ForeColor = AccentMini;
            miniFill.BackColor = AccentMini;
            miniBar.BackColor = Color.FromArgb(60, 60, 60);
            bool big = cmbMiniSize.SelectedIndex >= 2;
            miniInfo.Font = new Font("Segoe UI", big ? 9f : 7.5f);
            miniInfo.Height = S(big ? 18 : 14);
            double op = trkOpacity.Value / 100.0;
            // Click-through needs a see-through (layered) window
            if (chkClickThrough.Checked && op >= 1) op = 0.99;
            mini.Opacity = op;
            // A bigger size must not push it off the screen
            if (mini.Visible)
            {
                Rectangle wa = Screen.FromControl(mini).WorkingArea;
                int x = Math.Max(wa.Left, Math.Min(mini.Left, wa.Right - mini.Width));
                int y = Math.Max(wa.Top, Math.Min(mini.Top, wa.Bottom - mini.Height));
                if (x != mini.Left || y != mini.Top)
                {
                    Log.Write("DEBUG", "MINI", "Mini timer moved back onto the screen", new LD { { "from", mini.Left + "," + mini.Top }, { "to", x + "," + y } });
                    mini.Location = new Point(x, y); MiniPos = mini.Location;
                }
            }
            if (mini.IsHandleCreated) { try { Native.ClickThrough(mini.Handle, chkClickThrough.Checked); } catch { } }
            try { Native.RoundCorners(mini.Handle); } catch { }
        }

        public void ShowMini(bool noActivate = false)
        {
            SetMiniStyle();
            miniTime.Text = lblTime.Text;
            // First time, or no longer on a screen: bottom right of the main screen
            Rectangle wa = Screen.PrimaryScreen.WorkingArea;
            var corner = new Point(wa.Right - mini.Width - 20, wa.Bottom - mini.Height - 20);
            if (!MiniPos.HasValue) MiniPos = corner;
            bool onScreen = Screen.AllScreens.Any(s => s.WorkingArea.Contains(MiniPos.Value));
            if (!onScreen) MiniPos = corner;
            mini.Location = MiniPos.Value;
            Hide();
            if (noActivate)
            {
                // Game mode: show it without switching away from the full-screen game
                try { Native.ShowNoActivate(mini.Handle); } catch { mini.Show(); }
            }
            else mini.Show();
            mini.TopMost = true;
            SetMiniStyle();
            UpdateMiniInfo();
            Log.Write("INFO", "MINI", "Mini timer shown", new LD {
                { "no_activate", noActivate }, { "pos", mini.Left + "," + mini.Top }, { "size", mini.Width + "x" + mini.Height },
                { "size_index", cmbMiniSize.SelectedIndex }, { "opacity", mini.Opacity }, { "click_through", chkClickThrough.Checked },
                { "moved_to_primary", !onScreen } });
        }

        // ============================================================
        //  Statistics
        // ============================================================
        public List<StatEntry> GetLogEntries()
        {
            // Timer results from timer.history.log and all log parts (old and new line format)
            var list = new List<StatEntry>();
            var files = new List<string>();
            if (File.Exists(Log.HistoryFile)) files.Add(Log.HistoryFile);
            files.AddRange(Log.Files());
            foreach (string f in files)
            {
                try
                {
                    foreach (string line in ReadLinesShared(f))
                    {
                        var e = Core.GetStatEntry(line);
                        if (e != null) list.Add(e);
                    }
                }
                catch (Exception ex) { Log.Write("WARN", "STATS", "Could not read a log file", new LD { { "file", f }, { "error", ex.Message } }); }
            }
            return list;
        }

        public static List<string> ReadLinesShared(string path)
        {
            // The log may be open in another Timer window at the same time
            var lines = new List<string>();
            using (var fs = new FileStream(path, FileMode.Open, FileAccess.Read, FileShare.ReadWrite | FileShare.Delete))
            using (var r = new StreamReader(fs, Encoding.UTF8))
            {
                string l;
                while ((l = r.ReadLine()) != null) lines.Add(l);
            }
            return lines;
        }

        public void UpdateStats()
        {
            DateTime now = DateTime.Now;
            DateTime from;
            switch (cmbPeriod.SelectedIndex)
            {
                case 0: from = now.Date.AddDays(-(((int)now.DayOfWeek + 6) % 7)); break;   // Monday of this week
                case 1: from = new DateTime(now.Year, now.Month, 1); break;
                case 3: from = now.Date.AddDays(-29); break;                               // last 30 days
                default: from = DateTime.MinValue; break;
            }
            int chartDays = cmbChart.SelectedIndex == 1 ? 30 : 7;
            int timers = 0, cancel = 0, pomo = 0;
            long timerSec = 0, focus = 0, sw = 0, todaySec = 0;
            var days = new Dictionary<DateTime, long>();
            for (int i = 0; i < chartDays; i++) days[now.Date.AddDays(-i)] = 0;
            var byProfile = new Dictionary<string, long[]>();
            var doneDays = new List<DateTime>();

            var watch = Stopwatch.StartNew();
            var entries = GetLogEntries();
            StatEntries = entries;
            foreach (var e in entries)
            {
                long sec = e.Seconds;
                bool inPeriod = e.Date >= from;
                bool counted = true;
                switch (e.Kind)
                {
                    case "DONE": case "PROC": case "PSTART": case "IDLE": case "NETIDLE": if (inPeriod) { timers++; timerSec += sec; } break;
                    case "POMO": if (inPeriod) { pomo++; focus += sec; } break;
                    case "SWATCH": if (inPeriod) sw += sec; break;
                    case "CANCEL": if (inPeriod) cancel++; counted = false; break;
                }
                if (counted && days.ContainsKey(e.Date.Date)) days[e.Date.Date] += sec;
                if (counted) { doneDays.Add(e.Date); if (e.Date.Date == now.Date) todaySec += sec; }
                if (counted && inPeriod)
                {
                    string key = e.Profile != "" ? e.Profile : T("noProfile");
                    long[] v;
                    if (!byProfile.TryGetValue(key, out v)) { v = new long[2]; byProfile[key] = v; }
                    v[0]++; v[1] += sec;
                }
            }

            Log.Write("DEBUG", "STATS", "Statistics updated", new LD {
                { "period", cmbPeriod.SelectedIndex }, { "from", from }, { "entries", entries.Count }, { "timers", timers }, { "timer_s", timerSec },
                { "pomodoros", pomo }, { "focus_s", focus }, { "stopwatch_s", sw }, { "cancelled", cancel }, { "profiles", byProfile.Count }, { "ms", watch.ElapsedMilliseconds } });
            StatValues[0].Text = timers.ToString();
            StatValues[1].Text = Core.FormatDuration(timerSec);
            StatValues[2].Text = pomo.ToString();
            StatValues[3].Text = Core.FormatDuration(focus);
            StatValues[4].Text = Core.FormatDuration(sw);
            StatValues[5].Text = cancel.ToString();
            int streak = Core.GetStreak(doneDays, now);
            int goal = (int)nudGoal.Value;
            if (goal > 0) lblStreak.Text = TF("todayGoal", Core.FormatDuration(todaySec), Core.FormatDuration(goal * 60), streak);
            else lblStreak.Text = TF("todayStreak", Core.FormatDuration(todaySec), streak);
            lblStreak.ForeColor = goal > 0 && todaySec >= goal * 60 ? Pal.Accent : Pal.Fore;

            lvProfiles.BeginUpdate();
            lvProfiles.Items.Clear();
            foreach (var kv in byProfile.OrderByDescending(k => k.Value[1]))
            {
                var it = new ListViewItem(kv.Key);
                it.SubItems.Add(kv.Value[0].ToString());
                it.SubItems.Add(Core.FormatDuration(kv.Value[1]));
                lvProfiles.Items.Add(it);
            }
            lvProfiles.EndUpdate();

            var culture = CultureInfo.GetCultureInfo(Culture);
            var data = new List<KeyValuePair<string, int>>();
            for (int i = chartDays - 1; i >= 0; i--)
            {
                DateTime d = now.Date.AddDays(-i);
                // 30 days: only every 5th day gets a label, so they do not overlap
                string label = chartDays == 7 ? culture.DateTimeFormat.GetAbbreviatedDayName(d.DayOfWeek) : (i % 5 == 0 ? d.Day.ToString() : "");
                data.Add(new KeyValuePair<string, int>(label, (int)Math.Round(days[d] / 60.0)));
            }
            ChartData = data;
            pnlChart.Invalidate();
        }

        void PaintChart(object sender, PaintEventArgs e)
        {
            var data = ChartData;
            if (Pal == null) return;
            var s = (Control)sender;
            Graphics g = e.Graphics;
            // 9.1: the chart is a card; bars have round tops and a soft gradient
            g.Clear(Draw.ParentBack(s));
            Draw.Smooth(g);
            g.TextRenderingHint = System.Drawing.Text.TextRenderingHint.ClearTypeGridFit;
            float w = s.ClientSize.Width, h = s.ClientSize.Height;
            using (var card = Draw.Round(new RectangleF(0.5f, 0.5f, w - 1.5f, h - 1.5f), S(10)))
            using (var cb = new SolidBrush(Pal.Card))
            using (var cp = new Pen(Pal.Border))
            {
                g.FillPath(cb, card);
                g.DrawPath(cp, card);
            }
            if (data == null || data.Count == 0) return;
            int max = Math.Max(1, data.Max(d => d.Value));
            int n = data.Count;
            float slot = (w - S(24)) / n;
            float barW = slot * (n <= 7 ? 0.5f : 0.62f);
            float bse = h - S(26);
            float top = S(26);
            using (var txt = new SolidBrush(Pal.Fore))
            using (var muted = new SolidBrush(Pal.Muted))
            using (var pen = new Pen(Pal.Border))
            {
                g.DrawLine(pen, S(12), bse, w - S(12), bse);
                for (int i = 0; i < n; i++)
                {
                    int v = data[i].Value;
                    float bh = (bse - top) * v / max;
                    float x = S(12) + i * slot + (slot - barW) / 2;
                    if (bh > 0)
                    {
                        float rad = Math.Min(barW / 2, S(5));
                        var br = new RectangleF(x, bse - bh, barW, bh + rad);
                        var clip = g.Clip;
                        g.SetClip(new RectangleF(x - 1, bse - bh - 1, barW + 2, bh + 1));
                        using (var path = Draw.Round(br, rad))
                        using (var fill = new System.Drawing.Drawing2D.LinearGradientBrush(new RectangleF(x, bse - bh - 1, barW, bh + 2), Pal.Accent, Draw.Mix(Pal.Accent, Pal.Card, 0.45), 90f))
                            g.FillPath(fill, path);
                        g.Clip = clip;
                    }
                    string label = data[i].Key;
                    if (!string.IsNullOrEmpty(label))
                    {
                        SizeF sz = g.MeasureString(label, s.Font);
                        g.DrawString(label, s.Font, muted, x + barW / 2 - sz.Width / 2, bse + 4);
                    }
                    // 30 bars are narrow: minutes only above bars that have some
                    if (n <= 7 || v > 0)
                    {
                        string vt = v.ToString();
                        SizeF sz2 = g.MeasureString(vt, s.Font);
                        g.DrawString(vt, s.Font, v > 0 ? txt : muted, x + barW / 2 - sz2.Width / 2, bse - bh - sz2.Height - 1);
                    }
                }
            }
        }

        public void ExportStatsCsv()
        {
            // All timer results (from all log parts) as a table for Excel
            if (StatEntries == null) UpdateStats();
            using (var dlg = new SaveFileDialog { Filter = "CSV (*.csv)|*.csv", FileName = "Timer-statistics-" + DateTime.Now.ToString("yyyy-MM-dd") + ".csv" })
            {
                if (dlg.ShowDialog(this) != DialogResult.OK) return;
                WriteStatsCsv(dlg.FileName);
            }
        }

        public void WriteStatsCsv(string file)
        {
            var lines = new List<string> { "date;kind;seconds;profile" };
            foreach (var e in StatEntries ?? new List<StatEntry>())
                lines.Add(string.Format(Core.Inv, "{0};{1};{2};{3}", e.Date.ToString("yyyy-MM-dd HH:mm:ss", Core.Inv), e.Kind, e.Seconds, e.Profile.Replace(';', ',')));
            try
            {
                File.WriteAllLines(file, lines, new UTF8Encoding(true));
                Log.Write("INFO", "STATS", "Statistics exported", new LD { { "file", file }, { "rows", lines.Count - 1 } });
                ShowInfo(TF("csvSaved", file));
            }
            catch (Exception e) { Log.Write("ERROR", "STATS", "CSV could not be saved", Log.Error(e)); ShowInfo(e.Message); }
        }

        // ============================================================
        //  More timers (run at the same time as the main timer)
        // ============================================================
        public void ImportExtras(IList list)
        {
            Extras.Clear();
            DateTime now = DateTime.Now;
            foreach (object o in list)
            {
                var x = o as IDictionary<string, object>;
                if (x == null) continue;
                DateTime end;
                if (!DateTime.TryParse(Json.Str(x, "ends"), Core.Inv, DateTimeStyles.RoundtripKind, out end)) continue;
                end = end.ToLocalTime();
                if (end <= now)
                {
                    Log.Write("INFO", "TIMER", "A timer of More timers ended while Timer was closed", new LD { { "name", Json.Str(x, "name") }, { "ended", end }, { "command_not_run", Json.Str(x, "cmd") } });
                    continue;
                }
                Extras.Add(new Extra { Name = Json.Str(x, "name"), End = end, Cmd = Json.Str(x, "cmd"), Total = Json.Int(x, "total") });
            }
            if (Extras.Count > 0) Log.Write("INFO", "TIMER", "More timers continue", new LD { { "count", Extras.Count } });
            UpdateExtraList();
        }

        public void AddExtra()
        {
            int secs = (int)nudExH.Value * 3600 + (int)nudExM.Value * 60 + (int)nudExS.Value;
            if (secs <= 0) { ShowInfo(T("needTime")); return; }
            ExtraCount++;
            string name = txtExName.Text.Trim();
            if (name == "") name = TF("exDefault", ExtraCount);
            var x = new Extra { Name = name, End = DateTime.Now.AddSeconds(secs), Cmd = cmbExCmd.Text.Trim(), Total = secs };
            Extras.Add(x);
            Log.Write("INFO", "TIMER", string.Format("START  EXTRA {0} s", secs), new LD { { "run", 0 }, { "profile", name }, { "command", x.Cmd }, { "ends", x.End } });
            txtExName.Text = "";
            UpdateExtraList();
            SetKeepAwake(State != "idle");
            RequestSave();
        }

        public void RemoveExtra()
        {
            if (lvExtra.SelectedIndices.Count == 0) return;
            int i = lvExtra.SelectedIndices[0];
            if (i >= Extras.Count) return;
            var x = Extras[i];
            Extras.RemoveAt(i);
            Log.Write("INFO", "TIMER", "CANCEL", new LD { { "run", 0 }, { "mode", "EXTRA" }, { "profile", x.Name }, { "left_s", x.End - DateTime.Now } });
            UpdateExtraList();
            SetKeepAwake(State != "idle");
            RequestSave();
        }

        public void UpdateExtraList()
        {
            lvExtra.BeginUpdate();
            lvExtra.Items.Clear();
            DateTime now = DateTime.Now;
            foreach (var x in Extras)
            {
                var it = new ListViewItem(x.Name);
                it.SubItems.Add(Core.FormatSeconds((int)Math.Ceiling((x.End - now).TotalSeconds)));
                it.SubItems.Add(x.End.ToString("HH:mm"));
                it.SubItems.Add(x.Cmd);
                lvExtra.Items.Add(it);
            }
            lvExtra.EndUpdate();
        }

        void UpdateExtraTimes()
        {
            // Called by the ticker: ends the timers whose time is up, shows the time left
            if (Extras.Count == 0) return;
            DateTime now = DateTime.Now;
            var done = Extras.Where(x => x.End <= now).ToList();
            foreach (var x in done)
            {
                Extras.Remove(x);
                Log.Write("INFO", "TIMER", "DONE   EXTRA " + x.Total, new LD { { "run", 0 }, { "profile", x.Name }, { "late_ms", (int)(now - x.End).TotalMilliseconds }, { "command", x.Cmd } });
                bool hasMsg = Core.SplitCommands(x.Cmd).Any(IsMsg);
                PlayAlarm(chkPopup.Checked || hasMsg);
                string text = TF("exDone", x.Name);
                NotifyPhone(hasMsg ? MsgOf(x.Cmd, text) : text);
                if (!hasMsg)
                {
                    if (chkPopup.Checked) ShowPopup(text, "Timer", true, x.Cmd); else ShowBalloon(text);
                }
                RunCommand(x.Cmd);
            }
            if (done.Count > 0)
            {
                UpdateExtraList();
                SetKeepAwake(State != "idle");
                RequestSave();
            }
            else if (Visible && tabs.SelectedTab == tabExtra && lvExtra.Items.Count == Extras.Count)
            {
                for (int i = 0; i < Extras.Count; i++)
                    lvExtra.Items[i].SubItems[1].Text = Core.FormatSeconds((int)Math.Ceiling((Extras[i].End - now).TotalSeconds));
            }
        }
    }

}
