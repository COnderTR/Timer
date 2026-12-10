// ============================================================
//  Timer by CanOnder - Tools, Log tab, updates, install,
//  start with Windows, shortcuts, command line, export/import
// ============================================================
using System;
using System.Collections;
using System.Collections.Generic;
using System.Diagnostics;
using System.Drawing;
using System.IO;
using System.IO.Compression;
using System.Linq;
using System.Net;
using System.Security.Cryptography;
using System.Text;
using System.Text.RegularExpressions;
using System.Threading;
using System.Windows.Forms;
using Microsoft.Win32;

namespace TimerApp
{
    partial class MainForm
    {
        // Old batch files are read in the OEM code page, like cmd does
        public static readonly Encoding Oem = GetOem();
        static Encoding GetOem()
        {
            try { return Encoding.GetEncoding(System.Globalization.CultureInfo.CurrentCulture.TextInfo.OEMCodePage); } catch { return Encoding.Default; }
        }

        // ============================================================
        //  Tools
        // ============================================================
        public void StopScheduledShutdown()
        {
            int code = -1;
            try
            {
                var p = Process.Start(new ProcessStartInfo("shutdown.exe", "/a") { WindowStyle = ProcessWindowStyle.Hidden, CreateNoWindow = true, UseShellExecute = false });
                p.WaitForExit();
                code = p.ExitCode;
            }
            catch (Exception e) { Log.Write("WARN", "TOOLS", "shutdown /a could not run", Log.Error(e)); }
            Log.Write("INFO", "TOOLS", "shutdown /a run", new LD { { "exit_code", code }, { "cancelled", code == 0 } });
            if (code == 0)
            {
                Log.Write("INFO", "TOOLS", "SHUTDOWN cancelled");
                ShowInfo(T("shutCancelled"));
            }
            else ShowInfo(T("noShutdown"));
        }

        public static void ImportRecentLog()
        {
            // The Log tab shows the last lines of the log file, then every new line
            Log.Recent.Clear();
            if (!File.Exists(Log.File)) return;
            try
            {
                var all = ReadLinesShared(Log.File);
                for (int i = Math.Max(0, all.Count - 2000); i < all.Count; i++) Log.Recent.Add(all[i]);
            }
            catch { }
        }

        public void UpdateLogView()
        {
            Log.Dirty = false;
            LogViewAt = DateTime.Now;
            int filter = Math.Max(0, cmbLogFilter.SelectedIndex);
            var outl = new List<string>();
            for (int i = Log.Recent.Count - 1; i >= 0 && outl.Count < 1500; i--)
            {
                string l = Log.Recent[i];
                if (Core.TestLogFilter(l, filter)) outl.Add(l);
            }
            txtLog.Text = string.Join("\r\n", outl);
            if (File.Exists(Log.File)) lblLogInfo.Text = TF("logInfo", new FileInfo(Log.File).Length);
            else lblLogInfo.Text = T("logEmpty");
        }

        public void ClearTimerLog()
        {
            var files = Log.Files();
            if (File.Exists(Log.HistoryFile)) files.Add(Log.HistoryFile);
            if (files.Count == 0) return;
            if (!AskYesNo(T("clearLogQ"), MessageBoxIcon.Warning)) return;
            foreach (string f in files) { try { File.Delete(f); } catch { } }
            Log.Recent.Clear();
            Log.Write("INFO", "LOG", "Log cleared by the user", new LD { { "files", files.Count } });
            UpdateLogView();
        }

        public static void StartScript(string cmdFile, List<string> lines)
        {
            File.WriteAllLines(cmdFile, lines, Oem);
            Process.Start(new ProcessStartInfo("cmd.exe", "/c \"" + cmdFile + "\"") { WindowStyle = ProcessWindowStyle.Hidden, CreateNoWindow = true, UseShellExecute = false });
        }

        public static void StartCleanupAfterExit(IList<string> paths, string folder, bool wholeFolder)
        {
            // Timer.exe (and its folder) are in use while Timer runs. A small script waits until
            // this Timer has really closed (also while a message box is still open), then deletes them.
            int pid = Process.GetCurrentProcess().Id;
            string cmdFile = Path.Combine(Path.GetTempPath(), "timer_cleanup_" + pid + ".cmd");
            var lines = Core.WaitLines(pid, 900);
            foreach (string f in paths) lines.Add(string.Format("del /f /q \"{0}\" >nul 2>&1", f));
            if (!string.IsNullOrEmpty(folder))
                // Without /s, rd removes the folder only when it is empty (other files stay)
                lines.Add(wholeFolder ? string.Format("rd /s /q \"{0}\" >nul 2>&1", folder) : string.Format("rd \"{0}\" >nul 2>&1", folder));
            lines.Add("del \"%~f0\"");
            StartScript(cmdFile, lines);
            Log.Write("INFO", "TOOLS", "Clean-up after closing prepared", new LD { { "script", cmdFile }, { "files", paths.Count }, { "folder", folder }, { "whole_folder", wholeFolder } });
        }

        public void RemoveTimer()
        {
            if (State != "idle") { ShowInfo(T("stopFirst")); return; }
            if (!AskYesNo(TF("deleteQ", Root), MessageBoxIcon.Warning)) return;
            Log.Write("INFO", "TOOLS", "Deleting Timer and its files", new LD { { "folder", Root }, { "installed", IsInstalled() } });
            var paths = new[] { "Timer.exe", "Timer.ps1", "Timer.bat", "timer.ico", "timer.json", "timer.json.bak", "profiles.json",
                "timer.log", "timer.log.1", "timer.log.2", "timer.log.3", "timer.history.log", "Timer.exe.old",
                // the batch version 2.3 (installed from "Other versions")
                "cmdhelper.bat", "configuration.bat", "credits.bat", "deletimer.bat", "info.bat", "timermenu.bat", "tts.vbs", "updateinf.bat", "config.bat", "rtp" }
                .Select(f => Path.Combine(Root, f)).ToList();
            try { if (Directory.Exists(VersionsDir)) Directory.Delete(VersionsDir, true); } catch { }
            paths.Insert(0, ExePath);
            StartCleanupAfterExit(paths, Root, false);
            Log.NoLog = true;
            tray.Visible = false;
            foreach (string f in paths) { try { if (File.Exists(f)) File.Delete(f); } catch { } }
            try { File.Delete(Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.Desktop), "Timer.lnk")); } catch { }
            if (IsInstalled()) RemoveInstallInfo();
            SetStartup(false);
            if (!TestMode) MessageBox.Show(T("deleted"), "Timer");
            Deleted = true;
            ExitReason = "Timer deleted";
            Close();
        }

        // ============================================================
        //  Work in the background (downloads), so the window never freezes
        // ============================================================
        public void RunBackground(Func<object> work, Action<object, string, long> done)
        {
            // done runs on the window thread with (result, errorText, milliseconds)
            var watch = Stopwatch.StartNew();
            var t = new Thread(() =>
            {
                object result = null; string err = null;
                try { result = work(); } catch (Exception e) { err = e.InnerException != null ? e.InnerException.Message : e.Message; }
                try { BeginInvoke(new Action(() => done(result, err, watch.ElapsedMilliseconds))); } catch { }
            });
            t.IsBackground = true;
            t.Start();
        }

        public static object Web(string url, string outFile, int timeoutMs)
        {
            // Downloads text or a file with a short timeout
            try { ServicePointManager.SecurityProtocol |= (SecurityProtocolType)3072; } catch { }
            var req = (HttpWebRequest)WebRequest.Create(url);
            req.UserAgent = "Timer-by-CNDER";
            req.Timeout = timeoutMs;
            req.ReadWriteTimeout = timeoutMs;
            byte[] bytes;
            using (var resp = req.GetResponse())
            using (var stream = resp.GetResponseStream())
            using (var ms = new MemoryStream())
            {
                stream.CopyTo(ms);
                bytes = ms.ToArray();
            }
            if (!string.IsNullOrEmpty(outFile)) { File.WriteAllBytes(outFile, bytes); return outFile; }
            return Encoding.UTF8.GetString(bytes);
        }

        public static string FileSha256(string path)
        {
            using (var sha = SHA256.Create())
            using (var fs = new FileStream(path, FileMode.Open, FileAccess.Read, FileShare.ReadWrite))
                return BitConverter.ToString(sha.ComputeHash(fs)).Replace("-", "").ToLowerInvariant();
        }

        // ============================================================
        //  Updates from the GitHub releases
        // ============================================================
        static string TagOf(IDictionary<string, object> rel) { return Json.Str(rel, "tag_name").TrimStart('v', 'V'); }

        // The first version that can update itself
        public static readonly System.Version FirstSelfUpdate = new System.Version(4, 2);

        public static bool CanSelfUpdate(string tag)
        {
            var v = ToVersion(tag);
            return v == null || v >= FirstSelfUpdate;
        }

        static System.Version ToVersion(string s)
        {
            System.Version v;
            return System.Version.TryParse(s, out v) ? v : null;
        }

        public void CheckUpdate(bool manual)
        {
            // Asks GitHub for the newest release in the background and offers to install it
            if (UpdateBusy) { Log.Write("DEBUG", "UPDATE", "Check skipped: one is already running"); return; }
            UpdateBusy = true;
            if (manual) btnUpdate.Enabled = false;
            string url = "https://api.github.com/repos/" + Repo + "/releases/latest";
            Log.Write("INFO", "UPDATE", "Checking for updates", new LD { { "manual", manual }, { "url", url }, { "current", Version }, { "timeout_ms", 8000 } });
            RunBackground(() => Web(url, null, 8000), (res, err, ms) =>
            {
                UpdateBusy = false;
                btnUpdate.Enabled = true;
                string json = res as string;
                if (err != null || string.IsNullOrEmpty(json))
                {
                    Log.Write("WARN", "UPDATE", "Update check failed", new LD { { "error", err }, { "ms", ms } });
                    if (manual) ShowInfo(TF("updFailed", err));
                    return;
                }
                IDictionary<string, object> rel;
                try { rel = (IDictionary<string, object>)Json.Parse(json); }
                catch (Exception e)
                {
                    Log.Write("WARN", "UPDATE", "GitHub answer could not be read", new LD { { "error", e.Message }, { "bytes", json.Length } });
                    if (manual) ShowInfo(TF("updFailed", e.Message));
                    return;
                }
                string tag = TagOf(rel);
                var assets = Json.List(rel, "assets").Cast<IDictionary<string, object>>().Select(a => Json.Str(a, "name") + "(" + Json.Str(a, "size") + ")").ToList();
                Log.Write("INFO", "UPDATE", "Newest release found", new LD { { "tag", Json.Str(rel, "tag_name") }, { "published", Json.Str(rel, "published_at") }, { "assets", assets }, { "ms", ms } });
                System.Version newVer = ToVersion(tag), cur = ToVersion(Version);
                if (newVer == null) { Log.Write("WARN", "UPDATE", "Release tag is not a version", new LD { { "tag", tag } }); return; }
                if (!manual && SkipVersion != "" && tag == SkipVersion)
                {
                    Log.Write("INFO", "UPDATE", "Version skipped (it did not start before, or you went back from it)", new LD { { "tag", tag } }); return;
                }
                // Same version number, but the file on GitHub may be newer (a fixed build of this version)
                bool same = newVer == cur && IsNewBuild(rel);
                if (newVer < cur || (newVer == cur && !same))
                {
                    Log.Write("INFO", "UPDATE", "Timer is up to date", new LD { { "current", Version }, { "newest", tag } });
                    if (manual) ShowInfo(TF("updLatest", Version));
                    return;
                }
                if (State != "idle")
                {
                    Log.Write("INFO", "UPDATE", "Update found, but a timer is running", new LD { { "newest", tag }, { "state", State } });
                    if (manual) ShowInfo(T("stopFirst"));
                    return;
                }
                // Everything new since this version: the notes of all releases in between
                RunBackground(() => Web("https://api.github.com/repos/" + Repo + "/releases?per_page=100", null, 8000), (list, err2, ms2) =>
                {
                    string notes = same ? Json.Str(rel, "body").Replace("\r", "").Trim().Replace("\n", "\r\n")
                                        : Core.GetReleaseNotes(list as string, Version, tag, Json.Str(rel, "body"));
                    bool yes = TestMode || Dialogs.TextDialog(this, "Timer", TF("updHead", tag, Version), notes, true);
                    Log.Write("INFO", "UPDATE", "Update offered", new LD { { "newest", tag }, { "same_version_new_build", same }, { "list_error", err2 }, { "notes_chars", notes.Length }, { "accepted", yes } });
                    if (!yes || TestMode) return;
                    InstallUpdate(rel, tag);
                });
            });
        }

        bool IsNewBuild(IDictionary<string, object> rel)
        {
            // True when the release file for this version is not the same as the file running now
            foreach (IDictionary<string, object> a in Json.List(rel, "assets"))
            {
                var m = Regex.Match(Json.Str(a, "digest"), "^sha256:([0-9a-fA-F]{64})$");
                if (Json.Str(a, "name") != "Timer.exe" || !m.Success) continue;
                string remote = m.Groups[1].Value.ToLowerInvariant();
                try
                {
                    string local = FileSha256(ExePath);
                    Log.Write("DEBUG", "UPDATE", "Same version: comparing files", new LD { { "file", ExePath }, { "local_sha256", local }, { "release_sha256", remote } });
                    return local != remote;
                }
                catch (Exception e) { Log.Write("WARN", "UPDATE", "Own file could not be read", Log.Error(e)); return false; }
            }
            return false;
        }

        public void InstallUpdate(IDictionary<string, object> rel, string tag, Action beforeClose = null)
        {
            IDictionary<string, object> asset = null;
            foreach (IDictionary<string, object> a in Json.List(rel, "assets")) if (Json.Str(a, "name") == "Timer.exe") asset = a;
            // The file must be on the release, with GitHub's SHA-256 digest to check it
            Match m = asset == null ? Match.Empty : Regex.Match(Json.Str(asset, "digest"), "^sha256:([0-9a-fA-F]{64})$");
            if (asset == null || !m.Success)
            {
                Log.Write("ERROR", "UPDATE", "Release has no usable file", new LD { { "wanted", "Timer.exe" }, { "found", asset != null }, { "digest", asset == null ? "" : Json.Str(asset, "digest") } });
                ShowInfo(T("updNoFile")); return;
            }
            string expected = m.Groups[1].Value.ToLowerInvariant();
            string target = ExePath;
            string nw = target + ".new";
            string url = Json.Str(asset, "browser_download_url");
            Log.Write("INFO", "UPDATE", "Downloading", new LD { { "tag", tag }, { "file", "Timer.exe" }, { "bytes", Json.Get(asset, "size") }, { "url", url }, { "to", nw }, { "sha256", expected }, { "timeout_ms", 30000 } });
            lblStatus.Text = TF("updDownloading", tag);
            Cursor = Cursors.WaitCursor;
            btnUpdate.Enabled = false;
            Action<object, string, long> done = (file, err, ms) =>
            {
                Cursor = Cursors.Default;
                btnUpdate.Enabled = true;
                try
                {
                    if (err != null) throw new Exception(err);
                    // A broken or half-downloaded file is never used
                    string actual = FileSha256(nw);
                    Log.Write("INFO", "UPDATE", "Download finished", new LD { { "bytes", new FileInfo(nw).Length }, { "ms", ms }, { "sha256", actual }, { "matches", actual == expected } });
                    if (actual != expected) throw new Exception(T("updBadHash"));
                    SaveToCache(nw, tag, actual);
                    // Another Timer from the same file (in the tray, on another screen) keeps Timer.exe in use: close it first
                    if (!CloseOtherTimers(target)) throw new Exception(T("closeTimerFirst"));
                    // Timer.exe is in use, so a small script swaps the file after Timer closes, then starts it
                    string cmdFile = Path.Combine(Path.GetTempPath(), "timer_update_" + Process.GetCurrentProcess().Id + ".cmd");
                    StartScript(cmdFile, Core.UpdateScriptLines(target, nw, tag, Process.GetCurrentProcess().Id));
                    Log.Write("INFO", "UPDATE", "Swap script started; Timer.exe is replaced after Timer closes", new LD { { "script", cmdFile }, { "target", target } });
                }
                catch (Exception e)
                {
                    Log.Write("ERROR", "UPDATE", "Update failed", Log.Error(e));
                    try { File.Delete(nw); } catch { }
                    lblStatus.Text = T("ready");
                    ShowInfo(TF("updFailed", e.Message));
                    return;
                }
                Log.Write("INFO", "UPDATE", "UPDATE to " + tag, new LD { { "from", Version }, { "to", tag }, { "exe", true } });
                var tv = Core.ParseVersion(tag);
                PrepareSwitch(tag);
                OmitLastVersion = tv != null && tv < new System.Version(7, 1);
                if (beforeClose != null) beforeClose(); else SaveSettings();
                ExitReason = "update to " + tag;
                Deleted = true;   // close without questions
                Close();
            };
            // A copy saved on this PC with the same SHA-256 needs no download
            string cached = CacheFile(tag);
            try
            {
                if (File.Exists(cached) && FileSha256(cached) == expected)
                {
                    File.Copy(cached, nw, true);
                    Log.Write("INFO", "UPDATE", "Saved copy used, no download", new LD { { "tag", tag }, { "file", cached } });
                    done(nw, null, 0);
                    return;
                }
            }
            catch (Exception e) { Log.Write("WARN", "UPDATE", "Saved copy could not be used", Log.Error(e)); }
            if (url == "") { done(null, T("verOffline"), 0); return; }
            RunBackground(() => Web(url, nw, 30000), done);
        }

        // The batch versions (2.x) come as a zip: their files go next to Timer.exe and the shortcuts open Timer.bat.
        // Timer.exe stays, so opening it is the way back.
        public void InstallBatch(IDictionary<string, object> rel, string tag)
        {
            IDictionary<string, object> asset = null;
            foreach (IDictionary<string, object> a in Json.List(rel, "assets"))
                if (Json.Str(a, "name").EndsWith(".zip", StringComparison.OrdinalIgnoreCase)) asset = a;
            Match m = asset == null ? Match.Empty : Regex.Match(Json.Str(asset, "digest"), "^sha256:([0-9a-fA-F]{64})$");
            if (asset == null || !m.Success)
            {
                Log.Write("ERROR", "UPDATE", "Release has no usable file", new LD { { "wanted", "*.zip" }, { "found", asset != null } });
                ShowInfo(T("updNoFile")); return;
            }
            string expected = m.Groups[1].Value.ToLowerInvariant();
            string zip = Path.Combine(Path.GetTempPath(), "Timer-" + tag + ".zip");
            string url = Json.Str(asset, "browser_download_url");
            Log.Write("INFO", "UPDATE", "Downloading", new LD { { "tag", tag }, { "file", Json.Str(asset, "name") }, { "url", url }, { "to", zip }, { "sha256", expected } });
            lblStatus.Text = TF("updDownloading", tag);
            Cursor = Cursors.WaitCursor;
            btnUpdate.Enabled = false;
            RunBackground(() => Web(url, zip, 30000), (file, err, ms) =>
            {
                Cursor = Cursors.Default;
                btnUpdate.Enabled = true;
                var files = new List<string>();
                string bat = Path.Combine(Root, "Timer.bat");
                try
                {
                    if (err != null) throw new Exception(err);
                    string actual = FileSha256(zip);
                    Log.Write("INFO", "UPDATE", "Download finished", new LD { { "ms", ms }, { "sha256", actual }, { "matches", actual == expected } });
                    if (actual != expected) throw new Exception(T("updBadHash"));
                    // Only plain files of the batch version, straight into Timer's folder (config.bat of the user is never in the zip)
                    using (var z = ZipFile.OpenRead(zip))
                        foreach (var e in z.Entries)
                        {
                            string n = e.Name;
                            if (n == "" || n != e.FullName || !Regex.IsMatch(n, @"^[\w.-]+\.(bat|vbs)$", RegexOptions.IgnoreCase)) continue;
                            e.ExtractToFile(Path.Combine(Root, n), true);
                            files.Add(n);
                        }
                    if (!File.Exists(bat)) throw new Exception("Timer.bat");
                    // The shortcuts open the batch version, with Timer's icon
                    foreach (string lnk in new[] { Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.Programs), "Timer.lnk"),
                                                   Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.Desktop), "Timer.lnk") })
                        if (File.Exists(lnk)) NewShortcut(lnk, bat, ExePath);
                }
                catch (Exception e)
                {
                    Log.Write("ERROR", "UPDATE", "Update failed", Log.Error(e));
                    lblStatus.Text = T("ready");
                    ShowInfo(TF("updFailed", e.Message));
                    return;
                }
                finally { try { File.Delete(zip); } catch { } }
                Log.Write("INFO", "UPDATE", "UPDATE to " + tag, new LD { { "from", Version }, { "to", tag }, { "exe", false }, { "files", files }, { "folder", Root } });
                PrepareSwitch(tag);
                OmitLastVersion = true;
                SaveSettings();
                try { Process.Start(new ProcessStartInfo(bat) { WorkingDirectory = Root, UseShellExecute = true }); }
                catch (Exception e) { Log.Write("WARN", "UPDATE", "Timer.bat could not be started", Log.Error(e)); }
                ExitReason = "update to " + tag;
                Deleted = true;   // close without questions
                Close();
            });
        }

        public void UndoUpdate()
        {
            string old = ExePath + ".old";
            if (!File.Exists(old)) { ShowInfo(T("noOld")); return; }
            if (State != "idle") { ShowInfo(T("stopFirst")); return; }
            if (!AskYesNo(TF("undoQ", Version))) return;
            // The version that is left is not offered again by itself
            SkipVersion = Version;
            SaveSettings();
            Log.Write("INFO", "UPDATE", "Going back to the previous version", new LD { { "from", Version }, { "file", old } });
            int pid = Process.GetCurrentProcess().Id;
            var lines = Core.WaitLines(pid, 120);
            lines.Add(string.Format("move /y \"{0}\" \"{1}\" >nul 2>&1", old, ExePath));
            lines.Add(string.Format("start \"\" \"{0}\"", ExePath));
            lines.Add("del \"%~f0\"");
            StartScript(Path.Combine(Path.GetTempPath(), "timer_undo_" + pid + ".cmd"), lines);
            ExitReason = "went back to the previous version";
            Deleted = true;
            Close();
        }

        public static bool HasExe(IDictionary<string, object> rel)
        {
            foreach (IDictionary<string, object> a in Json.List(rel, "assets")) if (Json.Str(a, "name") == "Timer.exe") return true;
            return false;
        }

        public static bool IsWin7 { get { var v = Environment.OSVersion.Version; return v.Major == 6 && v.Minor <= 1; } }

        // ============================================================
        //  Other versions: saved copies, settings for the way back
        // ============================================================
        public static string VersionsDir { get { return Path.Combine(Root, "versions"); } }
        public static string SwitchFile { get { return Path.Combine(VersionsDir, "switch.json"); } }
        static string CacheFile(string tag) { return Path.Combine(VersionsDir, "Timer-" + tag + ".exe"); }

        // Every checked download stays in "versions", so going back and forth needs no download (and works offline)
        public void SaveToCache(string file, string tag, string sha)
        {
            try
            {
                Directory.CreateDirectory(VersionsDir);
                string c = CacheFile(tag);
                if (File.Exists(c) && FileSha256(c) == sha) return;
                File.Copy(file, c, true);
                Log.Write("DEBUG", "UPDATE", "Copy saved for later", new LD { { "tag", tag }, { "file", c } });
            }
            catch (Exception e) { Log.Write("WARN", "UPDATE", "Copy could not be saved", Log.Error(e)); }
        }

        // Before another version takes over: keep this version (exe and settings) for the way back,
        // and set "Start with Windows" and the Windows apps entry for what that version can do
        public void PrepareSwitch(string tag)
        {
            System.Version t = Core.ParseVersion(tag), c = Core.ParseVersion(Version);
            if (t == null || c == null || t == c) return;
            try
            {
                Directory.CreateDirectory(VersionsDir);
                if (!File.Exists(CacheFile(Version))) SaveToCache(ExePath, Version, FileSha256(ExePath));
                bool startup = IsStartup();
                if (t < c)
                {
                    SaveSettings();
                    if (File.Exists(SettingsFile)) File.Copy(SettingsFile, Path.Combine(VersionsDir, "settings-before.json"), true);
                    if (File.Exists(ProfileFile)) File.Copy(ProfileFile, Path.Combine(VersionsDir, "profiles-before.json"), true);
                    // An older switch that was never come back from keeps its "from" (the newest settings)
                    var old = File.Exists(SwitchFile) ? Json.Parse(File.ReadAllText(SwitchFile)) as IDictionary<string, object> : null;
                    var info = new OrderedDict { { "from", Version }, { "to", tag }, { "at", DateTime.Now.ToString("o") },
                        { "startup", startup || (old != null && Json.Bool(old, "startup")) } };
                    File.WriteAllText(SwitchFile, Json.Write(info), new UTF8Encoding(false));
                    var f = Core.Facts(t);
                    if (startup && !f.Startup) SetStartup(false);   // it has no such setting, so it could not be turned off there
                    else if (startup && !f.TrayArg)
                        using (var k = Registry.CurrentUser.CreateSubKey(RunKey)) k.SetValue("CanOnderTimer", "\"" + ExePath + "\"");
                }
                using (var k = Registry.CurrentUser.OpenSubKey(UninstallKey, true)) if (k != null) k.SetValue("DisplayVersion", tag);
                Log.Write("INFO", "UPDATE", "Ready for another version", new LD { { "from", Version }, { "to", tag }, { "settings_kept", t < c }, { "startup", startup } });
            }
            catch (Exception e) { Log.Write("WARN", "UPDATE", "Preparing for another version failed", Log.Error(e)); }
        }

        // Back from an older version: what it did not know comes back (called before settings and profiles are read)
        public string BackFrom = "";
        public int BackCount;
        public void ComeBackFromOlder()
        {
            if (!File.Exists(SwitchFile)) return;
            try
            {
                var info = Json.Parse(File.ReadAllText(SwitchFile)) as IDictionary<string, object>;
                System.Version from = Core.ParseVersion(Json.Str(info, "from")), cur = Core.ParseVersion(Version);
                if (from == null || cur == null || cur < from) return;   // still on an older version than the one left
                var added = new List<string>();
                int pf = 0;
                string sb = Path.Combine(VersionsDir, "settings-before.json"), pb = Path.Combine(VersionsDir, "profiles-before.json");
                var now = ReadSettingsFile(SettingsFile);
                var before = File.Exists(sb) ? ReadSettingsFile(sb) : null;
                if (now != null && before != null)
                {
                    added = Core.MergeSettings(now, before);
                    if (added.Count > 0) File.WriteAllText(SettingsFile, Json.Write(now), new UTF8Encoding(true));
                }
                if (File.Exists(ProfileFile) && File.Exists(pb))
                {
                    var pn = Json.Parse(File.ReadAllText(ProfileFile).TrimStart('\uFEFF')) as IList;
                    var po = Json.Parse(File.ReadAllText(pb).TrimStart('\uFEFF')) as IList;
                    pf = Core.MergeProfiles(pn, po);
                    if (pf > 0) File.WriteAllText(ProfileFile, Json.Write(pn), new UTF8Encoding(true));
                }
                bool startup = Json.Bool(info, "startup");
                if (startup) SetStartup(true);   // back on, with /tray again
                // The batch version had the shortcuts open Timer.bat, and Windows apps shows the version in use
                var to = Core.ParseVersion(Json.Str(info, "to"));
                if (to != null && Core.Facts(to).Kind == "batch")
                    foreach (string lnk in new[] { Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.Programs), "Timer.lnk"),
                                                   Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.Desktop), "Timer.lnk") })
                        if (File.Exists(lnk)) try { NewShortcut(lnk, ExePath); } catch { }
                using (var k = Registry.CurrentUser.OpenSubKey(UninstallKey, true)) if (k != null) k.SetValue("DisplayVersion", Version);
                BackFrom = Json.Str(info, "to"); BackCount = added.Count + pf;
                Log.Write("INFO", "UPDATE", "Back from an older version", new LD { { "left", Json.Str(info, "from") }, { "went_to", BackFrom },
                    { "since", Json.Str(info, "at") }, { "settings_back", added }, { "profile_fields_back", pf }, { "startup_back", startup } });
                foreach (string f in new[] { SwitchFile, sb, pb }) try { File.Delete(f); } catch { }
            }
            catch (Exception e) { Log.Write("WARN", "UPDATE", "Settings of the way back could not be read", Log.Error(e)); }
        }

        // The text beside the list of versions: what it is, what happens, what is new in it
        public string VersionDetails(IDictionary<string, object> rel, string newest, bool offline)
        {
            string tag = TagOf(rel);
            var v = Core.ParseVersion(tag);
            var sb = new StringBuilder();
            string pub = Json.Str(rel, "published_at");
            long size = 0;
            foreach (IDictionary<string, object> a in Json.List(rel, "assets"))
                if (Json.Str(a, "name") == "Timer.exe" || Json.Str(a, "name").EndsWith(".zip")) { object o = Json.Get(a, "size"); if (o != null) size = Convert.ToInt64(o); }
            sb.Append("Timer ").Append(tag);
            if (pub.Length >= 10) sb.Append("  ·  ").Append(pub.Substring(0, 10));
            if (v != null) sb.Append("  ·  ").Append(T("verKind_" + Core.Facts(v).Kind));
            if (size > 0) sb.Append("  ·  ").Append((size / 1048576.0).ToString("0.0", System.Globalization.CultureInfo.InvariantCulture)).Append(" MB");
            var marks = new List<string>();
            if (tag == Version) marks.Add(T("verNowTag"));
            if (tag == newest) marks.Add(T("verNewestTag"));
            if (File.Exists(CacheFile(tag))) marks.Add(T("verCachedTag"));
            if (marks.Count > 0) sb.Append("\r\n").Append(string.Join("  ·  ", marks));
            var keys = Core.VersionWarnings(tag, Version, IsWin7, LangCode, IsStartup(), IsInstalled());
            if (keys.Count > 0)
            {
                sb.Append("\r\n\r\n").Append(T("verWhat")).Append("\r\n");
                string langName = Lang.Names[Math.Max(0, Array.IndexOf(Lang.Codes, LangCode))];
                foreach (string k in keys) sb.Append(TF(k, tag, langName, Version)).Append("\r\n");
            }
            string body = Json.Str(rel, "body").Trim();
            if (body != "")
            {
                if (body.Length > 2500) body = body.Substring(0, 2500) + " ...";
                sb.Append("\r\n").Append(TF("verNotes", tag)).Append("\r\n").Append(body.Replace("\r\n", "\n").Replace("\n", "\r\n"));
            }
            return sb.ToString();
        }

        // The batch files of 2.x (config.bat, profiles\*.bat): only Timer 6.0 takes them over.
        // Offers to go to 6.0 first (asked once). True when 6.0 is being installed.
        bool OfferRouteVia60()
        {
            string pf = Path.Combine(Root, "profiles");
            bool batch = File.Exists(Path.Combine(Root, "config.bat"));
            try { batch = batch || (Directory.Exists(pf) && Directory.GetFiles(pf, "*.bat").Length > 0); } catch { }
            string prev = Saved == null ? "" : Core.GetPreviousVersion(Json.Str(Saved, "lastVersion"), Log.Recent, Saved.Keys, Version);
            if (!Core.NeedsRouteVia60(Saved != null, batch)) return false;
            OldDataAsked = true;
            bool yes = AskYesNo(T("oldDataQ"));
            Log.Write("INFO", "UPDATE", "Old settings found, Timer 6.0 offered", new LD { { "previous", prev }, { "batch_files", batch }, { "install_6_0", yes } });
            if (!yes) return false;
            RunBackground(() => Web("https://api.github.com/repos/" + Repo + "/releases/tags/v6.0", null, 10000), (res, err, ms) =>
            {
                IDictionary<string, object> rel = null;
                try { if (err == null) rel = Json.Parse(res as string) as IDictionary<string, object>; } catch (Exception e) { err = e.Message; }
                if (rel == null)
                {
                    Log.Write("WARN", "UPDATE", "Timer 6.0 could not be loaded", new LD { { "error", err } });
                    SaveSettings();
                    ShowInfo(TF("updFailed", err));
                    return;
                }
                InstallUpdate(rel, "6.0", () =>
                {
                    // Timer 6.0 takes the old files over only on its first start: remove what this version made
                    if (Saved == null) try { File.Delete(SettingsFile); } catch { }
                    if (ExampleProfilesMade) try { File.Delete(ProfileFile); } catch { }
                    Log.Write("INFO", "UPDATE", "Files of this version removed for Timer 6.0", new LD { { "settings", Saved == null }, { "profiles", ExampleProfilesMade } });
                });
            });
            return true;
        }

        // The versions saved in "versions" (used when GitHub cannot be reached)
        public List<IDictionary<string, object>> CachedReleases()
        {
            var list = new List<IDictionary<string, object>>();
            try
            {
                if (!Directory.Exists(VersionsDir)) return list;
                foreach (string f in Directory.GetFiles(VersionsDir, "Timer-*.exe"))
                {
                    string tag = Path.GetFileNameWithoutExtension(f).Substring(6);
                    if (Core.ParseVersion(tag) == null) continue;
                    var asset = new OrderedDict { { "name", "Timer.exe" }, { "digest", "sha256:" + FileSha256(f) }, { "browser_download_url", "" }, { "size", new FileInfo(f).Length } };
                    list.Add(new OrderedDict { { "tag_name", "v" + tag }, { "name", "Timer " + tag }, { "published_at", File.GetLastWriteTime(f).ToString("yyyy-MM-dd") },
                        { "body", "" }, { "assets", new List<object> { asset } } });
                }
            }
            catch (Exception e) { Log.Write("WARN", "UPDATE", "Saved copies could not be listed", Log.Error(e)); }
            return list;
        }

        public void ShowVersions()
        {
            if (State != "idle" || Extras.Count > 0) { ShowInfo(T("stopFirst")); return; }
            btnVersions.Enabled = false;
            Log.Write("INFO", "UPDATE", "Loading the list of versions");
            RunBackground(() => Web("https://api.github.com/repos/" + Repo + "/releases?per_page=50", null, 10000), (res, err, ms) =>
            {
                btnVersions.Enabled = true;
                string json = res as string;
                var rels = new List<IDictionary<string, object>>();
                bool offline = err != null || string.IsNullOrEmpty(json);
                if (!offline)
                {
                    try
                    {
                        foreach (object o in (IList)Json.Parse(json))
                        {
                            var r = o as IDictionary<string, object>;
                            if (r != null && Json.Str(r, "tag_name") != "" && !Json.Bool(r, "draft") && !Json.Bool(r, "prerelease")) rels.Add(r);
                        }
                    }
                    catch (Exception e) { Log.Write("WARN", "UPDATE", "List of versions could not be read", Log.Error(e)); offline = true; }
                }
                if (offline)
                {
                    // No connection: the copies saved on this PC can still be installed
                    Log.Write("WARN", "UPDATE", "List of versions failed, saved copies shown", new LD { { "error", err } });
                    rels = CachedReleases();
                    if (rels.Count == 0) { ShowInfo(TF("updFailed", err ?? "?")); return; }
                }
                // GitHub lists the releases in the order they were made: sort by version, newest first
                rels.Sort((a, b) => Core.CompareTags(Json.Str(a, "tag_name"), Json.Str(b, "tag_name")));
                string newest = offline ? "" : TagOf(rels[0]);
                int pick = Dialogs.PickVersion(this, rels, i => VersionDetails(rels[i], newest, offline), offline ? T("verOffline") : null);
                if (pick < 0) return;
                var rel = rels[pick];
                string tag = TagOf(rel);
                var keys = Core.VersionWarnings(tag, Version, IsWin7, LangCode, IsStartup(), IsInstalled());
                // A harder way back (no updater, or the batch version): one more question
                if ((keys.Contains("verNoUpdLine") || keys.Contains("verBatchSettings")) && !AskYesNo(TF("verAnyway", tag), MessageBoxIcon.Warning))
                {
                    Log.Write("INFO", "UPDATE", "Other version not installed after the warning", new LD { { "tag", tag } });
                    return;
                }
                Log.Write("INFO", "UPDATE", "Other version chosen", new LD { { "tag", tag }, { "current", Version }, { "batch", !HasExe(rel) }, { "warnings", keys }, { "offline", offline } });
                if (HasExe(rel)) InstallUpdate(rel, tag); else InstallBatch(rel, tag);
            });
        }

        // ============================================================
        //  Setup, install from Settings, uninstall from Windows apps
        // ============================================================
        public static bool IsInstalled()
        {
            // Native.SamePath: also when one path goes through a junction (C:\Users -> E:\Users)
            return Native.SamePath(Path.GetDirectoryName(ExePath), InstallDir);
        }

        public static void NewShortcut(string path, string target, string icon = null)
        {
            // WScript.Shell through late binding (no extra reference needed)
            Type t = Type.GetTypeFromProgID("WScript.Shell");
            object sh = Activator.CreateInstance(t);
            try
            {
                object lnk = t.InvokeMember("CreateShortcut", System.Reflection.BindingFlags.InvokeMethod, null, sh, new object[] { path });
                Type lt = lnk.GetType();
                Action<string, object> set = (n, v) => lt.InvokeMember(n, System.Reflection.BindingFlags.SetProperty, null, lnk, new[] { v });
                set("TargetPath", target);
                set("WorkingDirectory", Path.GetDirectoryName(target));
                set("IconLocation", (icon ?? target) + ",0");
                set("Description", "Timer by CanOnder");
                lt.InvokeMember("Save", System.Reflection.BindingFlags.InvokeMethod, null, lnk, null);
            }
            finally { System.Runtime.InteropServices.Marshal.FinalReleaseComObject(sh); }
        }

        public static void SetUninstallInfo(string exe)
        {
            // Shows Timer in Windows "Apps", where it can be uninstalled (no admin rights needed)
            int size = 0;
            try { size = (int)(new FileInfo(exe).Length / 1024); } catch { }
            using (var k = Registry.CurrentUser.CreateSubKey(UninstallKey))
            {
                k.SetValue("DisplayName", "Timer by CanOnder");
                k.SetValue("DisplayVersion", Version);
                k.SetValue("Publisher", "Can Onder");
                k.SetValue("DisplayIcon", exe + ",0");
                k.SetValue("InstallLocation", Path.GetDirectoryName(exe));
                k.SetValue("UninstallString", "\"" + exe + "\" /uninstall");
                k.SetValue("URLInfoAbout", "https://github.com/" + Repo);
                k.SetValue("NoModify", 1, RegistryValueKind.DWord);
                k.SetValue("NoRepair", 1, RegistryValueKind.DWord);
                k.SetValue("EstimatedSize", size, RegistryValueKind.DWord);
            }
        }

        // Asks to close the other Timer windows that run from this exe. False if one is still open.
        public bool CloseOtherTimers(string exe)
        {
            var others = OtherTimers(exe);
            if (others.Count == 0) return true;
            bool close = TestMode || AskYesNo(T("closeOthersQ"));
            Log.Write("INFO", "UPDATE", "Other Timer windows from the same file", new LD { { "pids", others.Select(p => p.Id).ToList() }, { "close", close } });
            if (!close) return false;
            foreach (var p in others)
            {
                try { p.CloseMainWindow(); } catch { }
                try
                {
                    if (!p.WaitForExit(8000) && (TestMode || AskYesNo(T("closeTimerForce"), MessageBoxIcon.Warning))) { p.Kill(); p.WaitForExit(5000); }
                }
                catch { }
            }
            bool ok = OtherTimers(exe).Count == 0;
            Log.Write(ok ? "INFO" : "WARN", "UPDATE", ok ? "Other Timer windows closed" : "Another Timer window is still open");
            return ok;
        }

        public static List<Process> OtherTimers(string exe)
        {
            // Other running Timer windows started from this exe (not this one)
            int me = Process.GetCurrentProcess().Id;
            var list = new List<Process>();
            foreach (var p in Process.GetProcessesByName(Path.GetFileNameWithoutExtension(exe)))
            {
                try { if (p.Id != me && Native.SamePath(p.MainModule.FileName, exe)) list.Add(p); } catch { }
            }
            return list;
        }

        public static string InstallTimer(bool desktop, Func<string, string> t)
        {
            // Copies Timer.exe to the user's programs folder and adds shortcuts. Returns the new exe path.
            Directory.CreateDirectory(InstallDir);
            string dst = Path.Combine(InstallDir, "Timer.exe");
            Log.Write("INFO", "INSTALL", "Installing", new LD { { "from", ExePath }, { "to", dst }, { "desktop_shortcut", desktop } });
            bool other = !Native.SamePath(ExePath, dst);
            if (other)
            {
                var others = OtherTimers(dst);
                if (others.Count > 0 && !TestMode)
                {
                    // Offer to close it (its own window asks first if a timer runs in it)
                    bool close = MessageBox.Show(t("closeTimerQ"), "Timer", MessageBoxButtons.YesNo, MessageBoxIcon.Question) == DialogResult.Yes;
                    Log.Write("INFO", "INSTALL", "Installed Timer is open", new LD { { "pids", others.Select(p => p.Id).ToList() }, { "close", close } });
                    if (close)
                        foreach (var p in others)
                        {
                            try { p.CloseMainWindow(); } catch { }
                            try { if (!p.WaitForExit(10000)) { if (MessageBox.Show(t("closeTimerForce"), "Timer", MessageBoxButtons.YesNo, MessageBoxIcon.Warning) == DialogResult.Yes) { p.Kill(); p.WaitForExit(5000); } } } catch { }
                        }
                    others = OtherTimers(dst);
                }
                if (others.Count > 0)
                {
                    Log.Write("WARN", "INSTALL", "Installed Timer is open, install stopped", new LD { { "pids", others.Select(p => p.Id).ToList() } });
                    throw new Exception(t("closeTimerFirst"));
                }
                File.Copy(ExePath, dst, true);
                Log.Write("DEBUG", "INSTALL", "Timer.exe copied");
            }
            // Bring settings, profiles and log along, if the new folder has none yet
            foreach (string f in new[] { "timer.json", "profiles.json", "timer.log", "timer.log.1", "timer.log.2", "timer.log.3", "timer.history.log" })
            {
                string from = Path.Combine(Root, f), to = Path.Combine(InstallDir, f);
                if (File.Exists(from) && !File.Exists(to) && !string.Equals(from, to, StringComparison.OrdinalIgnoreCase))
                {
                    File.Copy(from, to);
                    Log.Write("DEBUG", "INSTALL", "Data file copied", new LD { { "file", f } });
                }
            }
            string startLnk = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.Programs), "Timer.lnk");
            NewShortcut(startLnk, dst);
            if (desktop) NewShortcut(Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.Desktop), "Timer.lnk"), dst);
            SetUninstallInfo(dst);
            // "Start with Windows" moves to the installed copy
            if (IsStartup()) { try { using (var k = Registry.CurrentUser.CreateSubKey(RunKey)) k.SetValue("CanOnderTimer", "\"" + dst + "\" /tray"); } catch { } }
            Log.Write("INFO", "INSTALL", "Installed", new LD { { "exe", dst }, { "start_menu", startLnk }, { "desktop_shortcut", desktop }, { "uninstall_key", @"HKCU:\" + UninstallKey } });
            return dst;
        }

        public static void RemoveInstallInfo()
        {
            foreach (string p in new[] { Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.Programs), "Timer.lnk"),
                                         Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.Desktop), "Timer.lnk") })
            { try { File.Delete(p); } catch { } }
            try { Registry.CurrentUser.DeleteSubKeyTree(UninstallKey, false); } catch { }
        }

        public void InstallFromSettings()
        {
            if (IsInstalled()) return;
            if (State != "idle") { ShowInfo(T("stopFirst")); return; }
            if (!AskYesNo(TF("setupText", Version, InstallDir))) return;
            try
            {
                SaveSettings();
                string exe = InstallTimer(true, T);
                StartExe(exe);
                ExitReason = "installed, continuing in the installed copy";
                Deleted = true;   // close this copy without questions; the installed one is open now
                Close();
            }
            catch (Exception e)
            {
                Log.Write("ERROR", "INSTALL", "Install from Settings failed", Log.Error(e));
                ShowInfo(TF("setupFailed", e.Message));
            }
        }

        public static void StartExe(string exe)
        {
            Process.Start(new ProcessStartInfo(exe) { WorkingDirectory = Path.GetDirectoryName(exe), UseShellExecute = true });
        }

        public void UpdateInstallRow()
        {
            if (IsInstalled())
            {
                btnInstall.Enabled = false;
                btnInstall.Text = T("installed");
                ToolHelp[4].Text = TF("installedHelp", InstallDir);
            }
            else
            {
                btnInstall.Enabled = true;
                btnInstall.Text = T("install");
                ToolHelp[4].Text = T("installHelp");
            }
        }

        // ============================================================
        //  Start with Windows, keyboard shortcuts, command line
        // ============================================================
        public static bool IsStartup()
        {
            try { using (var k = Registry.CurrentUser.OpenSubKey(RunKey)) return k != null && k.GetValue("CanOnderTimer") != null; } catch { return false; }
        }

        public static void SetStartup(bool on)
        {
            try
            {
                if (on)
                {
                    string cmd = "\"" + ExePath + "\" /tray";
                    using (var k = Registry.CurrentUser.CreateSubKey(RunKey)) k.SetValue("CanOnderTimer", cmd);
                    Log.Write("INFO", "APP", "Starts with Windows", new LD { { "command", cmd } });
                }
                else if (IsStartup())
                {
                    using (var k = Registry.CurrentUser.OpenSubKey(RunKey, true)) k.DeleteValue("CanOnderTimer", false);
                    Log.Write("INFO", "APP", "Does not start with Windows any more");
                }
            }
            catch (Exception e) { Log.Write("ERROR", "APP", "Start with Windows could not be changed", Log.Error(e)); }
        }

        public void CheckHotkeys()
        {
            // Called by the ticker: Ctrl+Alt+F9 open, Ctrl+Alt+F10 pause, Ctrl+Alt+F11 mini (each press once)
            if (!chkHotkeys.Checked) return;
            int k = 0;
            try { k = Native.HotkeyDown(); } catch { return; }
            if (k == HotkeyLast) return;
            HotkeyLast = k;
            if (k == 0) return;
            Log.Write("INFO", "UI", "Keyboard shortcut", new LD { { "key", new[] { "", "Ctrl+Alt+F9", "Ctrl+Alt+F10", "Ctrl+Alt+F11" }[k] } });
            switch (k)
            {
                case 1: ShowMainWindow(); break;
                case 2: if (State != "idle") SwitchPause(); break;
                case 3: if (mini.Visible) ShowMainWindow(); else ShowMini(true); break;
            }
        }

        public void UseTimerArgs(TimerArgs r)
        {
            if (r.Errors.Count > 0) Log.Write("WARN", "APP", "Command line not understood", new LD { { "parts", r.Errors } });
            if (r.Profile != "")
            {
                var p = FindProfile(r.Profile);
                if (p != null)
                {
                    UpdateProfileList(PName(p));
                    UseProfile(p);
                    if (r.Mode == "") r.Mode = Json.Str(p, "mode");
                }
                else Log.Write("WARN", "APP", "Profile from the command line not found", new LD { { "name", r.Profile } });
            }
            if (r.Mode == "COUNTDOWN" && r.Seconds > 0) SetCountdownValue(r.Seconds);
            if (r.Mode == "CLOCK") SetClockValue(r.Clock);
            if (r.Command != null) cmbCommand.Text = r.Command;
            if (r.Mode != "" && (r.Mode != "COUNTDOWN" || GetCountdownSeconds() > 0))
            {
                SetMode(r.Mode);
                Log.Write("INFO", "APP", "Started from the command line", new LD { { "mode", r.Mode }, { "seconds", r.Seconds }, { "clock", r.Clock }, { "profile", r.Profile } });
                StartTimer();
            }
            if (r.Mini) ShowMini();
            else if (r.Tray) { Hide(); Log.Write("INFO", "UI", "Started in the tray"); }
        }

        // ============================================================
        //  Report a problem, export / import settings
        // ============================================================
        public string NewProblemReport(bool quiet = false)
        {
            // One zip on the desktop: logs, settings, profiles and the computer information of this start
            string zip = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.Desktop), "Timer-report-" + DateTime.Now.ToString("yyyy-MM-dd-HHmmss") + ".zip");
            string tmp = Path.Combine(Path.GetTempPath(), "timer-report-" + Process.GetCurrentProcess().Id);
            try
            {
                if (Directory.Exists(tmp)) Directory.Delete(tmp, true);
                Directory.CreateDirectory(tmp);
                var files = Log.Files();
                foreach (string f in new[] { Log.HistoryFile, SettingsFile, ProfileFile }) if (File.Exists(f)) files.Add(f);
                foreach (string f in files)
                {
                    // (the log is open: read it shared)
                    File.WriteAllLines(Path.Combine(tmp, Path.GetFileName(f)), ReadLinesShared(f), new UTF8Encoding(false));
                }
                var info = Log.Recent.Where(l => l.Contains(" #" + Log.SessionId + " ") && Regex.IsMatch(l, " (APP|ENV) ")).Take(12).ToList();
                File.WriteAllLines(Path.Combine(tmp, "computer.txt"), info, Encoding.UTF8);
                ZipFile.CreateFromDirectory(tmp, zip);
                Directory.Delete(tmp, true);
                Log.Write("INFO", "TOOLS", "Problem report made", new LD { { "file", zip }, { "files", files.Count } });
                if (quiet) return zip;
                ShowInfo(TF("reportDone", zip));
                Process.Start("explorer.exe", "/select,\"" + zip + "\"");
            }
            catch (Exception e)
            {
                Log.Write("ERROR", "TOOLS", "Problem report could not be made", Log.Error(e));
                ShowInfo(e.Message);
            }
            return zip;
        }

        public void ExportTimerSettings(string path = null)
        {
            if (path == null)
            {
                using (var dlg = new SaveFileDialog { Filter = "Timer (*.json)|*.json", FileName = "Timer-settings-" + DateTime.Now.ToString("yyyy-MM-dd") + ".json" })
                {
                    if (dlg.ShowDialog(this) != DialogResult.OK) return;
                    path = dlg.FileName;
                }
            }
            try
            {
                var o = new OrderedDict { { "app", "Timer by CanOnder" }, { "version", Version }, { "exported", DateTime.Now.ToString("s", Core.Inv) },
                    { "settings", GetSettingsObject() }, { "profiles", Profiles.Cast<object>().ToList() } };
                File.WriteAllText(path, Json.Write(o) + "\r\n", new UTF8Encoding(true));
                Log.Write("INFO", "TOOLS", "Settings exported", new LD { { "file", path }, { "profiles", Profiles.Count } });
                ShowInfo(TF("csvSaved", path));
            }
            catch (Exception e) { Log.Write("ERROR", "TOOLS", "Settings could not be exported", Log.Error(e)); ShowInfo(e.Message); }
        }

        public void ImportTimerSettings(string path = null)
        {
            if (State != "idle") { ShowInfo(T("stopFirst")); return; }
            if (path == null)
            {
                using (var dlg = new OpenFileDialog { Filter = "Timer (*.json)|*.json" })
                {
                    if (dlg.ShowDialog(this) != DialogResult.OK) return;
                    path = dlg.FileName;
                }
            }
            IDictionary<string, object> o = null;
            try { o = Json.Parse(File.ReadAllText(path, Encoding.UTF8)) as IDictionary<string, object>; } catch { }
            var st = Json.Obj(o, "settings");
            if (o == null || Json.Str(o, "app") != "Timer by CanOnder" || st == null)
            {
                Log.Write("WARN", "TOOLS", "Not a Timer settings file", new LD { { "file", path } }); ShowInfo(T("importBad")); return;
            }
            if (!AskYesNo(T("importQ"))) return;
            if (File.Exists(SettingsFile)) File.Copy(SettingsFile, SettingsBak, true);
            Profiles.Clear();
            foreach (object po in Json.List(o, "profiles"))
            {
                var p = po as OrderedDict;
                if (p != null && PName(p) != "") Profiles.Add(p);
            }
            SaveProfiles();
            UpdateProfileList();
            UseSettings(st);
            string lang = Json.Str(st, "lang");
            if (Array.IndexOf(Lang.Codes, lang) >= 0) cmbLanguage.SelectedIndex = Array.IndexOf(Lang.Codes, lang);
            if (Has(st, "dark")) chkDark.Checked = Json.Bool(st, "dark");
            if (Has(st, "accent")) cmbAccent.SelectedIndex = Math.Max(0, Math.Min(5, Json.Int(st, "accent")));
            SaveSettings();
            Log.Write("INFO", "TOOLS", "Settings imported", new LD { { "file", path }, { "from_version", Json.Str(o, "version") }, { "profiles", Profiles.Count } });
            ShowInfo(T("imported"));
        }

        public void SelectSoundFile()
        {
            using (var dlg = new OpenFileDialog { Filter = "WAV (*.wav)|*.wav" })
            {
                if (dlg.ShowDialog(this) != DialogResult.OK)
                {
                    if (cmbMelody.SelectedIndex == 3 && SoundFile == "") { Loading = true; cmbMelody.SelectedIndex = 0; Loading = false; }
                    return;
                }
                SoundFile = dlg.FileName;
            }
            Log.Write("INFO", "UI", "Own alarm sound chosen", new LD { { "file", SoundFile } });
            Loading = true; cmbMelody.SelectedIndex = 3; Loading = false;
            Alarm = null; NewAlarmSound(); PlayAlarm(); RequestSave();
        }

        public void TrimMemory(string why)
        {
            // Gives memory that is not needed now back to Windows (lower number in Task Manager)
            try
            {
                var p = Process.GetCurrentProcess();
                long before = p.WorkingSet64;
                Native.TrimMemory();
                p.Refresh();
                Log.Write("INFO", "APP", "Unused memory given back", new LD { { "why", why }, { "before_mb", Math.Round(before / 1048576.0, 1) }, { "after_mb", Math.Round(p.WorkingSet64 / 1048576.0, 1) } });
            }
            catch (Exception e) { Log.Write("WARN", "APP", "Memory could not be given back", Log.Error(e)); }
        }

        // ============================================================
        //  The log at the start: everything about this computer
        // ============================================================
        static object Reg(string key, string name)
        {
            try { return Registry.GetValue(key, name, null); } catch { return null; }
        }

        static string ScreenData()
        {
            return string.Join(";", Screen.AllScreens.Select(sc => string.Format("{0}{1}x{2}@{3},{4}(work {5}x{6})",
                sc.Primary ? "*" : "", sc.Bounds.Width, sc.Bounds.Height, sc.Bounds.X, sc.Bounds.Y, sc.WorkingArea.Width, sc.WorkingArea.Height)));
        }

        public static void WriteSessionInfo(string mode, IList<string> args)
        {
            var p = Process.GetCurrentProcess();
            var os = new LD();
            const string cv = @"HKEY_LOCAL_MACHINE\SOFTWARE\Microsoft\Windows NT\CurrentVersion";
            object name = Reg(cv, "ProductName");
            if (name != null)
            {
                os.Add("name", Convert.ToString(name));
                object rel = Reg(cv, "DisplayVersion");
                os.Add("release", Convert.ToString(rel ?? Reg(cv, "ReleaseId")));
                os.Add("build", string.Format("{0}.{1}", Reg(cv, "CurrentBuild"), Reg(cv, "UBR")));
                object sp = Reg(cv, "CSDVersion");
                if (sp != null) os.Add("sp", Convert.ToString(sp));
            }
            else os.Add("name", Environment.OSVersion.VersionString);
            os.Add("version", Environment.OSVersion.Version.ToString());
            os.Add("os64", Environment.Is64BitOperatingSystem);
            os.Add("process64", Environment.Is64BitProcess);
            string net = Convert.ToString(Reg(@"HKEY_LOCAL_MACHINE\SOFTWARE\Microsoft\NET Framework Setup\NDP\v4\Full", "Release"));
            bool admin = false;
            try { admin = new System.Security.Principal.WindowsPrincipal(System.Security.Principal.WindowsIdentity.GetCurrent()).IsInRole(System.Security.Principal.WindowsBuiltInRole.Administrator); } catch { }

            Log.Write("INFO", "APP", "Timer " + Version + " started", new LD {
                { "version", Version }, { "date", VersionDate }, { "how", "Timer.exe (C#)" }, { "mode", mode == "" ? "normal" : mode },
                { "pid", p.Id }, { "session", Log.SessionId }, { "process_started", p.StartTime }, { "args", args } });
            Log.Write("INFO", "ENV", "Windows", os);
            Log.Write("INFO", "ENV", ".NET", new LD { { "clr", Environment.Version.ToString() }, { "net_release", net },
                { "apartment", Thread.CurrentThread.GetApartmentState() } });
            Log.Write("INFO", "ENV", "User and region", new LD {
                { "admin", admin }, { "culture", System.Globalization.CultureInfo.CurrentCulture.Name }, { "ui_culture", System.Globalization.CultureInfo.CurrentUICulture.Name },
                { "timezone", TimeZoneInfo.Local.Id }, { "utc_offset", TimeZoneInfo.Local.GetUtcOffset(DateTime.Now).ToString() }, { "oem_codepage", Oem.CodePage } });
            Log.Write("INFO", "ENV", "Screens", new LD { { "screens", ScreenData() }, { "dpi_scale", DpiScale } });
            Log.Write("INFO", "ENV", "Files", new LD {
                { "root", Root }, { "exe", ExePath }, { "log", Log.File }, { "settings_exists", File.Exists(SettingsFile) },
                { "profiles_exists", File.Exists(ProfileFile) }, { "backup_exists", File.Exists(SettingsBak) }, { "log_parts", Log.Files().Count } });
        }
    }
}
