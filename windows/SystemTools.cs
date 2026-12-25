using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.IO;
using System.Linq;
using System.Runtime.InteropServices;
using System.Text.RegularExpressions;
using Microsoft.Win32;

namespace PCOptimizer
{
    internal static class Native
    {
        [StructLayout(LayoutKind.Sequential)]
        public struct MemoryStatus
        {
            public uint Length, Load;
            public ulong Total, Available, TotalPage, AvailablePage, TotalVirtual, AvailableVirtual, Extended;
        }

        [StructLayout(LayoutKind.Sequential)]
        public struct AnimationInfo { public uint Size; public int MinAnimate; }

        [DllImport("kernel32.dll")] public static extern bool GlobalMemoryStatusEx(ref MemoryStatus status);
        [DllImport("kernel32.dll")] public static extern bool GetSystemTimes(out long idle, out long kernel, out long user);
        [DllImport("kernel32.dll")] public static extern uint SetThreadExecutionState(uint flags);
        [DllImport("user32.dll")] public static extern bool SystemParametersInfo(uint action, uint param, ref int value, uint flags);
        [DllImport("user32.dll")] public static extern bool SystemParametersInfo(uint action, uint param, IntPtr value, uint flags);
        [DllImport("user32.dll")] public static extern bool SystemParametersInfo(uint action, uint param, ref AnimationInfo value, uint flags);
        [DllImport("shell32.dll", CharSet = CharSet.Unicode)] public static extern int SHEmptyRecycleBin(IntPtr window, string path, uint flags);
        [DllImport("user32.dll")] public static extern int GetWindowLong(IntPtr window, int index);
        [DllImport("user32.dll")] public static extern int SetWindowLong(IntPtr window, int index, int value);
    }

    public static class Metrics
    {
        private static long lastIdle, lastTotal;

        public static void Memory(out double used, out double total)
        {
            var status = new Native.MemoryStatus();
            status.Length = (uint)Marshal.SizeOf(typeof(Native.MemoryStatus));
            Native.GlobalMemoryStatusEx(ref status);
            total = Math.Max(1, status.Total);
            used = status.Total - status.Available;
        }

        public static double Cpu()
        {
            long idle, kernel, user;
            Native.GetSystemTimes(out idle, out kernel, out user);
            long total = kernel + user; // il tempo kernel comprende già quello inattivo
            long span = total - lastTotal;
            double load = span > 0 ? 1 - (double)(idle - lastIdle) / span : 0;
            lastIdle = idle;
            lastTotal = total;
            return Math.Max(0, Math.Min(1, load));
        }

        public static void Disk(out double free, out double total)
        {
            var drive = new DriveInfo(Path.GetPathRoot(Environment.SystemDirectory));
            free = drive.AvailableFreeSpace;
            total = Math.Max(1, drive.TotalSize);
        }

        public static string CpuName()
        {
            using (var key = Registry.LocalMachine.OpenSubKey(@"HARDWARE\DESCRIPTION\System\CentralProcessor\0"))
                return (key == null ? null : key.GetValue("ProcessorNameString") as string) ?? "Sconosciuto";
        }

        public static string Bytes(double value)
        {
            if (value >= 1 << 30) return (value / (1 << 30)).ToString("0.0") + " GB";
            return (value / (1 << 20)).ToString("0") + " MB";
        }
    }

    /// <summary>Modifica reversibile: il valore precedente viene salvato nel registro.</summary>
    public sealed class Tweak
    {
        public string Id, Title, Detail;
        public Func<string> Read;
        public Action<string> Write;
        public string Optimized;

        private const string Backup = @"Software\PCOptimizer\Backup";
        private const string Missing = "__assente__";

        public bool Applied
        {
            get
            {
                using (var key = Registry.CurrentUser.OpenSubKey(Backup))
                    return key != null && key.GetValue(Id) != null;
            }
        }

        public void Set(bool on)
        {
            using (var key = Registry.CurrentUser.CreateSubKey(Backup))
            {
                if (on && key.GetValue(Id) == null)
                {
                    key.SetValue(Id, Read() ?? Missing);
                    Write(Optimized);
                }
                else if (!on && key.GetValue(Id) != null)
                {
                    var old = (string)key.GetValue(Id);
                    Write(old == Missing ? null : old);
                    key.DeleteValue(Id);
                }
            }
        }

        private static Tweak Dword(string id, string title, string detail, string path, string name, int optimized)
        {
            return new Tweak
            {
                Id = id, Title = title, Detail = detail, Optimized = optimized.ToString(),
                Read = () =>
                {
                    using (var key = Registry.CurrentUser.OpenSubKey(path))
                    {
                        var value = key == null ? null : key.GetValue(name);
                        return value == null ? null : value.ToString();
                    }
                },
                Write = value =>
                {
                    using (var key = Registry.CurrentUser.CreateSubKey(path))
                    {
                        if (value == null) key.DeleteValue(name, false);
                        else key.SetValue(name, int.Parse(value), RegistryValueKind.DWord);
                    }
                }
            };
        }

        private static Tweak Effect(string id, string title, uint get, uint set)
        {
            return new Tweak
            {
                Id = id, Title = title, Detail = "", Optimized = "0",
                Read = () => { int v = 0; Native.SystemParametersInfo(get, 0, ref v, 0); return v.ToString(); },
                Write = v => Native.SystemParametersInfo(set, 0, (IntPtr)int.Parse(v ?? "1"), 3)
            };
        }

        private static Tweak Minimize()
        {
            Func<Native.AnimationInfo> current = () =>
            {
                var info = new Native.AnimationInfo { Size = 8 };
                Native.SystemParametersInfo(0x48u, 8, ref info, 0);
                return info;
            };
            return new Tweak
            {
                Id = "minimize", Title = "Niente animazione quando riduci a icona", Detail = "", Optimized = "0",
                Read = () => current().MinAnimate.ToString(),
                Write = v =>
                {
                    var info = new Native.AnimationInfo { Size = 8, MinAnimate = int.Parse(v ?? "1") };
                    Native.SystemParametersInfo(0x49u, 8, ref info, 3);
                }
            };
        }

        public static readonly List<Tweak> All = new List<Tweak>
        {
            Minimize(),
            Effect("client", "Controlli senza animazioni", 0x1042, 0x1043),
            Effect("menu", "Menu senza animazioni", 0x1002, 0x1003),
            Dword("transparency", "Niente trasparenze", "Alleggerisce la scheda grafica.",
                  @"Software\Microsoft\Windows\CurrentVersion\Themes\Personalize", "EnableTransparency", 0),
            Dword("gamemode", "Modalità gioco di Windows", "Dà priorità al gioco in primo piano.",
                  @"Software\Microsoft\GameBar", "AutoGameModeEnabled", 1),
            Dword("dvr", "Niente registrazione in background", "La registrazione di Xbox Game Bar costa FPS.",
                  @"System\GameConfigStore", "GameDVR_Enabled", 0),
            Dword("capture", "Niente acquisizione schermate dei giochi", "",
                  @"Software\Microsoft\Windows\CurrentVersion\GameDVR", "AppCaptureEnabled", 0)
        };
    }

    public static class Games
    {
        private static readonly string[] Heavy =
            { "chrome", "msedge", "firefox", "opera", "brave", "discord", "spotify", "teams", "ms-teams", "steam", "epicgameslauncher", "zoom" };

        public static List<Process> OpenApps()
        {
            int session = Process.GetCurrentProcess().SessionId, own = Process.GetCurrentProcess().Id;
            return Process.GetProcesses()
                .Where(p => p.SessionId == session && p.Id != own && p.MainWindowHandle != IntPtr.Zero)
                .Where(p => p.ProcessName != "explorer" && !p.ProcessName.ToLower().Contains("roblox"))
                .OrderBy(p => p.ProcessName).ToList();
        }

        public static bool IsHeavy(Process p) { return Heavy.Contains(p.ProcessName.ToLower()); }

        public static bool RobloxRunning { get { return Process.GetProcessesByName("RobloxPlayerBeta").Length > 0; } }

        public static bool LaunchRoblox()
        {
            using (var key = Registry.ClassesRoot.OpenSubKey("roblox"))
                if (key == null) return false;
            Process.Start(new ProcessStartInfo("roblox://") { UseShellExecute = true });
            return true;
        }

        private const string HighPerformance = "8c5e7fda-e8bf-4a96-9a85-a6e23a8c635c";
        private const string Settings = @"Software\PCOptimizer";

        private static string Run(string file, string args, out bool ok)
        {
            var info = new ProcessStartInfo(file, args)
                { UseShellExecute = false, CreateNoWindow = true, RedirectStandardOutput = true };
            using (var p = Process.Start(info))
            {
                var output = p.StandardOutput.ReadToEnd();
                p.WaitForExit();
                ok = p.ExitCode == 0;
                return output;
            }
        }

        public static bool PowerBoosted
        {
            get
            {
                using (var key = Registry.CurrentUser.OpenSubKey(Settings))
                    return key != null && key.GetValue("PreviousPlan") != null;
            }
        }

        public static bool SetPower(bool boost)
        {
            bool ok;
            using (var key = Registry.CurrentUser.CreateSubKey(Settings))
            {
                if (boost)
                {
                    var current = Regex.Match(Run("powercfg", "/getactivescheme", out ok), "[0-9a-fA-F-]{36}").Value;
                    if (current.Length == 0) return false;
                    Run("powercfg", "/setactive " + HighPerformance, out ok);
                    if (ok && !PowerBoosted) key.SetValue("PreviousPlan", current);
                    return ok;
                }
                var previous = key.GetValue("PreviousPlan") as string;
                if (previous == null) return true;
                Run("powercfg", "/setactive " + previous, out ok);
                if (ok) key.DeleteValue("PreviousPlan");
                return ok;
            }
        }
    }

    public sealed class CleanCategory
    {
        public string Title, Detail;
        public string[] Folders;
        public TimeSpan MinimumAge;
        public bool RecycleBin, Selected;
        public double Size;

        public static List<CleanCategory> Defaults()
        {
            var local = Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData);
            var temp = Path.GetTempPath();
            return new List<CleanCategory>
            {
                new CleanCategory { Title = "Log e file temporanei di Roblox", Detail = "Chiudi Roblox prima.", Selected = true,
                    Folders = new[] { Path.Combine(local, @"Roblox\logs"), Path.Combine(temp, "Roblox") } },
                new CleanCategory { Title = "File temporanei", Detail = "Solo quelli più vecchi di un giorno.", Selected = true,
                    Folders = new[] { temp }, MinimumAge = TimeSpan.FromDays(1) },
                new CleanCategory { Title = "Svuota il Cestino", Detail = "Definitivo.", RecycleBin = true, Folders = new string[0] }
            };
        }

        private IEnumerable<FileInfo> Files()
        {
            var pending = new Stack<string>(Folders.Where(Directory.Exists));
            var limit = DateTime.Now - MinimumAge;
            while (pending.Count > 0)
            {
                var folder = new DirectoryInfo(pending.Pop());
                FileInfo[] files;
                try
                {
                    // I collegamenti non si seguono: si cancella solo ciò che sta davvero qui dentro.
                    foreach (var child in folder.GetDirectories())
                        if ((child.Attributes & FileAttributes.ReparsePoint) == 0) pending.Push(child.FullName);
                    files = folder.GetFiles();
                }
                catch (Exception) { continue; }
                foreach (var file in files)
                    if (file.LastWriteTime <= limit) yield return file;
            }
        }

        public double Measure() { return Files().Sum(f => { try { return (double)f.Length; } catch (IOException) { return 0; } }); }

        /// <summary>Restituisce quanti file erano in uso o protetti.</summary>
        public int Clean()
        {
            if (RecycleBin) { Native.SHEmptyRecycleBin(IntPtr.Zero, null, 7); return 0; }
            int failed = 0;
            foreach (var file in Files().ToList())
                try { file.Delete(); } catch (Exception) { failed++; }
            return failed;
        }
    }

    public static class Startup
    {
        private const string RunKey = @"Software\Microsoft\Windows\CurrentVersion\Run";
        private const string OffKey = @"Software\PCOptimizer\DisabledRun";

        public static List<KeyValuePair<string, bool>> Items()
        {
            var list = new List<KeyValuePair<string, bool>>();
            foreach (var pair in new[] { new { Path = RunKey, On = true }, new { Path = OffKey, On = false } })
                using (var key = Registry.CurrentUser.OpenSubKey(pair.Path))
                    if (key != null)
                        list.AddRange(key.GetValueNames().Select(n => new KeyValuePair<string, bool>(n, pair.On)));
            return list.OrderBy(i => i.Key).ToList();
        }

        public static void Set(string name, bool on)
        {
            using (var from = Registry.CurrentUser.CreateSubKey(on ? OffKey : RunKey))
            using (var to = Registry.CurrentUser.CreateSubKey(on ? RunKey : OffKey))
            {
                var value = from.GetValue(name, null, RegistryValueOptions.DoNotExpandEnvironmentNames);
                if (value == null) return;
                to.SetValue(name, value, from.GetValueKind(name));
                from.DeleteValue(name);
            }
        }
    }
}
