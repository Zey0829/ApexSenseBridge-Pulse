using System;
using System.Collections;
using System.Collections.Generic;
using System.Diagnostics;
using System.Globalization;
using System.IO;
using System.Security.Principal;
using System.Text;
using System.Threading;
using System.Web.Script.Serialization;
using System.Windows.Forms;
using Microsoft.Win32;

[assembly: System.Reflection.AssemblyTitle("ApexSenseBridge Pulse Launcher")]
[assembly: System.Reflection.AssemblyDescription("One-click launcher and automatic route setup for ApexSenseBridge Pulse")]
[assembly: System.Reflection.AssemblyProduct("ApexSenseBridge Pulse")]
[assembly: System.Reflection.AssemblyCompany("ApexSenseBridge contributors")]
[assembly: System.Reflection.AssemblyVersion("1.3.0.0")]
[assembly: System.Reflection.AssemblyFileVersion("1.3.0.0")]
[assembly: System.Reflection.AssemblyInformationalVersion("1.3.0-pulse")]

namespace ApexSenseBridgePulse
{
    internal static class Program
    {
        private const string ProductName = "ApexSenseBridge Pulse";
        private const string ReleaseLabel = "1.3.0-pulse";
        private const string OfficialServiceName = "Flydigi Space Station Service";
        private const string ScheduledTaskName = "ApexSenseBridgePulse-OfficialService";
        private const string UsbipVersion = "0.9.8.0";
        private const string HidHideVersion = "1.5.230";
        private const string TrayProcessName = "ApexSenseBridgeTray";
        private const string TrayExitEventName = "Local\\ApexSenseBridge.Tray.Exit.v1";
        private const string UsbipUninstallKey = @"SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\{199505b0-b93d-4521-a8c7-897818e0205a}_is1";
        private const string HidHideUninstallKey = @"SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\{01E0AB21-D1CC-42B4-9DFF-84FFE4F26DAF}";

        private static readonly JavaScriptSerializer Serializer = new JavaScriptSerializer
        {
            MaxJsonLength = int.MaxValue,
            RecursionLimit = 100
        };

        private static readonly string[] DefaultTelemetryExecutables = new[]
        {
            "ForzaHorizon4.exe",
            "ForzaHorizon5.exe",
            "ForzaHorizon6.exe",
            "forza_gaming.desktop.x64_release_final.exe",
            "forza_steamworks_release_final.exe",
            "ForzaMotorsport7.exe"
        };

        private static string BaseDir
        {
            get { return AppDomain.CurrentDomain.BaseDirectory; }
        }

        private static string ConfigDir
        {
            get
            {
                string testRoot = Environment.GetEnvironmentVariable("APEX_PULSE_CONFIG_ROOT");
                if (!string.IsNullOrWhiteSpace(testRoot)) return testRoot;
                return Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData), "ApexSenseBridge");
            }
        }

        private static string DataDir
        {
            get
            {
                string testData = Environment.GetEnvironmentVariable("APEX_PULSE_DATA_DIR");
                if (!string.IsNullOrWhiteSpace(testData)) return testData;
                string installed = Path.Combine(BaseDir, "Data");
                if (Directory.Exists(installed)) return installed;
                return BaseDir;
            }
        }

        private static string SettingsPath { get { return Path.Combine(ConfigDir, "tray_settings.json"); } }
        private static string StatePath { get { return Path.Combine(ConfigDir, "pulse_state.json"); } }
        private static string LogPath { get { return Path.Combine(Path.Combine(ConfigDir, "logs"), "pulse_launcher.log"); } }

        [STAThread]
        private static int Main(string[] args)
        {
            bool configure = HasArg(args, "--configure");
            bool installTask = HasArg(args, "--install-task");
            bool removeTask = HasArg(args, "--remove-task");
            bool shutdown = HasArg(args, "--shutdown");
            bool background = HasArg(args, "--background");
            bool show = HasArg(args, "--show") || args.Length == 0;

            try
            {
                if (removeTask) return RemoveOfficialServiceTask();
                if (installTask) return InstallOfficialServiceTask();
                if (shutdown) return ShutdownTrayAndBridge();
                if (configure)
                {
                    if (IsTrayRunning())
                    {
                        Log("Configure skipped because ApexSenseBridgeTray is running; it reads settings only at startup.");
                        return 2;
                    }
                    return EnsureConfig() ? 0 : 1;
                }
                if (background)
                {
                    if (IsTrayRunning())
                    {
                        Log("Background start skipped; Tray is already running.");
                        return 0;
                    }
                    if (!DriversReady())
                    {
                        Log("Background start skipped; usbip-win2/HidHide are not ready. Double-click Pulse to install drivers.");
                        return 0;
                    }
                    if (!EnsureConfig()) return 1;
                    return StartTray(false);
                }
                if (show)
                {
                    if (!IsTrayRunning())
                    {
                        if (!DriversReady())
                        {
                            DialogResult answer = MessageBox.Show(
                                "ApexSenseBridge Pulse 需要先安装控制器驱动（usbip-win2 / HidHide）。\r\n\r\n现在安装吗？安装过程会短暂重启所有 USB 3.0 接口，键鼠会断几秒。",
                                ProductName,
                                MessageBoxButtons.YesNo,
                                MessageBoxIcon.Question);
                            if (answer != DialogResult.Yes) return 0;
                            int driverResult = RunDriverInstall();
                            if (driverResult != 0)
                            {
                                MessageBox.Show(
                                    "驱动安装没有完成（退出码 " + driverResult.ToString(CultureInfo.InvariantCulture) +
                                    "）。请查看安装目录中的 driver-install.log，重新运行 Pulse 再试。",
                                    ProductName, MessageBoxButtons.OK, MessageBoxIcon.Warning);
                                return driverResult;
                            }
                            if (DriversReady())
                            {
                                MessageBox.Show(
                                    "驱动已安装。请先重启 Windows，再双击 ApexSenseBridge Pulse。",
                                    ProductName, MessageBoxButtons.OK, MessageBoxIcon.Information);
                            }
                            return 0;
                        }
                        if (!EnsureConfig())
                        {
                            MessageBox.Show(
                                "Pulse 无法写入或读取设置文件。详情见日志：\r\n" + LogPath,
                                ProductName, MessageBoxButtons.OK, MessageBoxIcon.Warning);
                            return 1;
                        }
                    }
                    return StartTray(true);
                }
                return 0;
            }
            catch (Exception ex)
            {
                Log("Unhandled: " + ex);
                if (show || background) { /* silent for background; show handled by callers */ }
                return 1;
            }
        }

        private static bool HasArg(string[] args, string wanted)
        {
            if (args == null) return false;
            foreach (string arg in args)
            {
                if (string.Equals(arg, wanted, StringComparison.OrdinalIgnoreCase)) return true;
            }
            return false;
        }

        private static bool IsTrayRunning()
        {
            try { return Process.GetProcessesByName(TrayProcessName).Length > 0; }
            catch { return false; }
        }

        private static int StartTray(bool showDashboard)
        {
            string tray = Path.Combine(BaseDir, "ApexSenseBridgeTray.exe");
            if (!File.Exists(tray))
            {
                Log("Tray executable not found: " + tray);
                if (showDashboard)
                {
                    MessageBox.Show("找不到 ApexSenseBridgeTray.exe：\r\n" + tray, ProductName, MessageBoxButtons.OK, MessageBoxIcon.Error);
                }
                return 3;
            }
            try
            {
                var info = new ProcessStartInfo
                {
                    FileName = tray,
                    WorkingDirectory = BaseDir,
                    UseShellExecute = false
                };
                if (showDashboard) info.Arguments = "--show";
                Process.Start(info);
                Log("Started ApexSenseBridgeTray.exe" + (showDashboard ? " --show" : " (background)"));
                return 0;
            }
            catch (Exception ex)
            {
                Log("Failed to start Tray: " + ex.Message);
                if (showDashboard)
                {
                    MessageBox.Show("启动 ApexSenseBridge Tray 失败：\r\n" + ex.Message, ProductName, MessageBoxButtons.OK, MessageBoxIcon.Error);
                }
                return 4;
            }
        }

        private static bool DriversReady()
        {
            try
            {
                using (RegistryKey hklm = RegistryKey.OpenBaseKey(RegistryHive.LocalMachine, RegistryView.Registry64))
                {
                    string usbipVersion = ReadString(hklm, UsbipUninstallKey, "DisplayVersion", RegistryValueKind.String);
                    string hidHideVersion = ReadString(hklm, HidHideUninstallKey, "DisplayVersion", RegistryValueKind.String);
                    bool usbipServices = KeyExists(hklm, @"SYSTEM\CurrentControlSet\Services\usbip2_ude") &&
                                         KeyExists(hklm, @"SYSTEM\CurrentControlSet\Services\usbip2_filter");
                    bool hidHideService = KeyExists(hklm, @"SYSTEM\CurrentControlSet\Services\HidHide");
                    return string.Equals((usbipVersion ?? string.Empty).Trim(), UsbipVersion, StringComparison.OrdinalIgnoreCase) &&
                           usbipServices &&
                           string.Equals((hidHideVersion ?? string.Empty).Trim(), HidHideVersion, StringComparison.OrdinalIgnoreCase) &&
                           hidHideService;
                }
            }
            catch (Exception ex)
            {
                Log("Driver check failed: " + ex.Message);
                return false;
            }
        }

        private static string ReadString(RegistryKey root, string subKey, string name, RegistryValueKind kind)
        {
            try
            {
                using (RegistryKey key = root.OpenSubKey(subKey, false))
                {
                    if (key == null) return null;
                    object value = key.GetValue(name);
                    return value == null ? null : Convert.ToString(value, CultureInfo.InvariantCulture);
                }
            }
            catch { return null; }
        }

        private static bool KeyExists(RegistryKey root, string subKey)
        {
            try
            {
                using (RegistryKey key = root.OpenSubKey(subKey, false)) return key != null;
            }
            catch { return false; }
        }

        private static int RunDriverInstall()
        {
            string script = Path.Combine(BaseDir, "Install-Drivers.ps1");
            if (!File.Exists(script))
            {
                MessageBox.Show("找不到 Install-Drivers.ps1：\r\n" + script, ProductName, MessageBoxButtons.OK, MessageBoxIcon.Error);
                return 2;
            }
            string powerShell = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.Windows),
                @"System32\WindowsPowerShell\v1.0\powershell.exe");
            try
            {
                var info = new ProcessStartInfo
                {
                    FileName = powerShell,
                    Arguments = "-NoProfile -ExecutionPolicy Bypass -File \"" + script + "\"",
                    WorkingDirectory = BaseDir,
                    UseShellExecute = true,
                    Verb = "runas"
                };
                using (Process process = Process.Start(info))
                {
                    if (process == null) return 1;
                    process.WaitForExit();
                    Log("Driver installer exit code: " + process.ExitCode.ToString(CultureInfo.InvariantCulture));
                    return process.ExitCode;
                }
            }
            catch (Exception ex)
            {
                Log("Driver installer launch failed: " + ex.Message);
                int code = 1;
                var win32 = ex as System.ComponentModel.Win32Exception;
                if (win32 != null) code = win32.NativeErrorCode;
                return code == 0 ? 1 : code;
            }
        }

        private static int ShutdownTrayAndBridge()
        {
            try
            {
                using (var exitEvent = EventWaitHandle.OpenExisting(TrayExitEventName))
                {
                    exitEvent.Set();
                    Log("Signalled Tray exit event.");
                }
            }
            catch (WaitHandleCannotBeOpenedException)
            {
                Log("Tray exit event not found; Tray may already be closed or still an older build.");
            }
            catch (Exception ex)
            {
                Log("Tray exit event failed: " + ex.Message);
            }

            WaitForTrayExit(10000);
            RunEngineCommand("stop-active-sessions", 15000);
            RunEngineCommand("restore-controller-visibility", 15000);
            return 0;
        }

        private static void WaitForTrayExit(int timeoutMilliseconds)
        {
            int waited = 0;
            while (waited < timeoutMilliseconds)
            {
                if (!IsTrayRunning()) return;
                System.Threading.Thread.Sleep(200);
                waited += 200;
            }
        }

        private static void RunEngineCommand(string command, int timeoutMilliseconds)
        {
            string engine = Path.Combine(BaseDir, "ApexSenseBridge.exe");
            if (!File.Exists(engine)) return;
            try
            {
                var info = new ProcessStartInfo
                {
                    FileName = engine,
                    Arguments = command,
                    WorkingDirectory = BaseDir,
                    UseShellExecute = false,
                    CreateNoWindow = true
                };
                using (Process process = Process.Start(info))
                {
                    if (process == null) return;
                    if (!process.WaitForExit(timeoutMilliseconds))
                    {
                        Log("Engine command '" + command + "' timed out.");
                        return;
                    }
                    Log("Engine command '" + command + "' exit code " + process.ExitCode.ToString(CultureInfo.InvariantCulture));
                }
            }
            catch (Exception ex)
            {
                Log("Engine command '" + command + "' failed: " + ex.Message);
            }
        }

        private static bool IsAdministrator()
        {
            try
            {
                using (WindowsIdentity identity = WindowsIdentity.GetCurrent())
                {
                    var principal = new WindowsPrincipal(identity);
                    return principal.IsInRole(WindowsBuiltInRole.Administrator);
                }
            }
            catch { return false; }
        }

        private static bool OfficialServiceExists()
        {
            try
            {
                using (RegistryKey hklm = RegistryKey.OpenBaseKey(RegistryHive.LocalMachine, RegistryView.Registry64))
                {
                    return KeyExists(hklm, @"SYSTEM\CurrentControlSet\Services\" + OfficialServiceName);
                }
            }
            catch { return false; }
        }

        private static int InstallOfficialServiceTask()
        {
            if (!OfficialServiceExists())
            {
                Log("Official service task skipped; '" + OfficialServiceName + "' is not installed.");
                return 0;
            }
            if (!IsAdministrator())
            {
                Log("Official service task requires administrator rights.");
                return 5;
            }
            string xmlPath = Path.Combine(Path.GetTempPath(), ScheduledTaskName + ".xml");
            try
            {
                string xml =
                    "<?xml version=\"1.0\" encoding=\"UTF-16\"?>\r\n" +
                    "<Task version=\"1.2\" xmlns=\"http://schemas.microsoft.com/windows/2004/02/mit/task\">\r\n" +
                    "  <RegistrationInfo><Description>Starts Flydigi Space Station Service at boot for ApexSenseBridge Pulse official-route games.</Description></RegistrationInfo>\r\n" +
                    "  <Triggers><BootTrigger><Enabled>true</Enabled></BootTrigger></Triggers>\r\n" +
                    "  <Principals><Principal id=\"Author\"><UserId>S-1-5-18</UserId><RunLevel>HighestAvailable</RunLevel></Principal></Principals>\r\n" +
                    "  <Settings><MultipleInstancesPolicy>IgnoreNew</MultipleInstancesPolicy><DisallowStartIfOnBatteries>false</DisallowStartIfOnBatteries><StopIfGoingOnBatteries>false</StopIfGoingOnBatteries><AllowHardTerminate>true</AllowHardTerminate><StartWhenAvailable>true</StartWhenAvailable><RunOnlyIfIdle>false</RunOnlyIfIdle><WakeToRun>false</WakeToRun><ExecutionTimeLimit>PT1M</ExecutionTimeLimit><Priority>7</Priority></Settings>\r\n" +
                    "  <Actions Context=\"Author\"><Exec><Command>C:\\Windows\\System32\\WindowsPowerShell\\v1.0\\powershell.exe</Command><Arguments>-NoProfile -NonInteractive -WindowStyle Hidden -Command \"Start-Service -Name 'Flydigi Space Station Service' -ErrorAction SilentlyContinue\"</Arguments></Exec></Actions>\r\n" +
                    "</Task>\r\n";
                File.WriteAllText(xmlPath, xml, Encoding.Unicode);
                int code = RunProcess("schtasks.exe",
                    "/Create /TN \"" + ScheduledTaskName + "\" /XML \"" + xmlPath + "\" /F",
                    true, 30000);
                Log("Official service task install exit code " + code.ToString(CultureInfo.InvariantCulture));
                return code == 0 ? 0 : 1;
            }
            catch (Exception ex)
            {
                Log("Official service task install failed: " + ex.Message);
                return 1;
            }
            finally
            {
                try { if (File.Exists(xmlPath)) File.Delete(xmlPath); } catch { }
            }
        }

        private static int RemoveOfficialServiceTask()
        {
            int code = RunProcess("schtasks.exe", "/Delete /TN \"" + ScheduledTaskName + "\" /F", true, 30000);
            Log("Official service task removal exit code " + code.ToString(CultureInfo.InvariantCulture));
            return 0;
        }

        private static int RunProcess(string fileName, string arguments, bool hidden, int timeoutMilliseconds)
        {
            var info = new ProcessStartInfo
            {
                FileName = fileName,
                Arguments = arguments,
                UseShellExecute = false,
                CreateNoWindow = hidden
            };
            using (Process process = Process.Start(info))
            {
                if (process == null) return 1;
                if (!process.WaitForExit(timeoutMilliseconds))
                {
                    try { process.Kill(); } catch { }
                    return 124;
                }
                return process.ExitCode;
            }
        }

        private static bool EnsureConfig()
        {
            try
            {
                Directory.CreateDirectory(ConfigDir);
                Directory.CreateDirectory(Path.Combine(ConfigDir, "logs"));
                var routes = LoadRoutesConfig();
                var officialTable = LoadOfficialTable();
                var asbGames = LoadAsbGames();

                Dictionary<string, object> settings = null;
                bool settingsFileExisted = File.Exists(SettingsPath);
                if (settingsFileExisted)
                {
                    settings = LoadDictionary(SettingsPath);
                    if (settings == null)
                    {
                        Log("Settings file is not valid JSON; refusing to overwrite: " + SettingsPath);
                        return false;
                    }
                }
                else
                {
                    settings = new Dictionary<string, object>(StringComparer.OrdinalIgnoreCase);
                }

                bool telemetryEnabled = GetBool(routes, "telemetry_enabled", true);
                List<string> rawTelemetry = GetStringList(routes, "telemetry_executables");
                if (rawTelemetry == null) rawTelemetry = new List<string>(DefaultTelemetryExecutables);
                var forceCommunityKeys = GetForceCommunityExeKeys(routes, officialTable, asbGames);
                List<string> telemetryExecutables = NormalizeTelemetryExecutables(rawTelemetry, forceCommunityKeys);
                int telemetryUdpPort = Math.Max(1, Math.Min(65535, GetInt(routes, "telemetry_udp_port", 5301)));
                int telemetryRedlinePercent = Math.Max(0, Math.Min(100, GetInt(routes, "telemetry_redline_percent", 92)));
                int telemetryRedlineReleasePercent = Math.Max(0, Math.Min(100, GetInt(routes, "telemetry_redline_release_percent", 85)));
                int telemetryTopGear = Math.Max(0, Math.Min(12, GetInt(routes, "telemetry_top_gear", 0)));

                object existingTelemetryRouting;
                bool pulseTelemetryRouting = TryGetValue(settings, "PulseTelemetryRouting", out existingTelemetryRouting)
                    ? GetBool(settings, "PulseTelemetryRouting", telemetryEnabled)
                    : telemetryEnabled;
                var telemetryExeKeys = new HashSet<string>(StringComparer.OrdinalIgnoreCase);
                foreach (string exe in telemetryExecutables)
                {
                    string key = ExeKey(exe);
                    if (key.Length > 0) telemetryExeKeys.Add(key);
                }
                bool telemetryActive = telemetryEnabled && pulseTelemetryRouting;
                List<string> telemetryExclusions;
                var autoExcluded = ComputeAutoExclusions(routes, officialTable, asbGames, telemetryExeKeys, telemetryActive, out telemetryExclusions);

                Dictionary<string, object> state = LoadDictionary(StatePath);
                bool firstRun = state == null || !GetBool(state, "configured", false) || !File.Exists(SettingsPath);
                if (state == null) state = new Dictionary<string, object>(StringComparer.OrdinalIgnoreCase);
                List<string> previousAuto = GetStringList(state, "auto_excluded");
                if (previousAuto == null) previousAuto = new List<string>();

                string beforeJson = Serializer.Serialize(settings);

                bool defaultAudioAssist = GetBool(routes, "audio_assist", true);
                bool defaultAutoDetect = GetBool(routes, "auto_detect_games", true);
                bool defaultPulseAutoRouting = GetBool(routes, "auto_route", true);
                object existingAudioAssist;
                object existingAutoDetect;
                object existingPulseAutoRouting;
                bool audioAssist = TryGetValue(settings, "AudioAssist", out existingAudioAssist)
                    ? GetBool(settings, "AudioAssist", defaultAudioAssist)
                    : defaultAudioAssist;
                bool autoDetect = TryGetValue(settings, "AutoDetectGames", out existingAutoDetect)
                    ? GetBool(settings, "AutoDetectGames", defaultAutoDetect)
                    : defaultAutoDetect;
                bool pulseAutoRouting = TryGetValue(settings, "PulseAutoRouting", out existingPulseAutoRouting)
                    ? GetBool(settings, "PulseAutoRouting", defaultPulseAutoRouting)
                    : defaultPulseAutoRouting;
                settings["AudioAssist"] = audioAssist;
                settings["AutoDetectGames"] = autoDetect;
                settings["PulseAutoRouting"] = pulseAutoRouting;
                settings["PulseTelemetryRouting"] = pulseTelemetryRouting;
                if (firstRun || !settings.ContainsKey("TriggerOnAdaptiveTriggers")) settings["TriggerOnAdaptiveTriggers"] = true;
                if (firstRun || !settings.ContainsKey("TriggerOnHapticFeedback")) settings["TriggerOnHapticFeedback"] = true;
                if (firstRun || !settings.ContainsKey("EnableRumble")) settings["EnableRumble"] = true;
                if (firstRun && !settings.ContainsKey("EnableNotifications")) settings["EnableNotifications"] = true;
                if (firstRun) EnsureApex5RumbleEnabled(settings);

                List<string> currentExcluded = GetStringList(settings, "ExcludedGames");
                if (currentExcluded == null) currentExcluded = new List<string>();
                var previousAutoSet = new HashSet<string>(previousAuto, StringComparer.OrdinalIgnoreCase);
                var merged = new List<string>();
                var seen = new HashSet<string>(StringComparer.OrdinalIgnoreCase);
                foreach (string item in currentExcluded)
                {
                    if (string.IsNullOrWhiteSpace(item)) continue;
                    if (previousAutoSet.Contains(item)) continue;
                    if (seen.Add(item)) merged.Add(item);
                }
                if (pulseAutoRouting)
                {
                    foreach (string item in autoExcluded)
                    {
                        if (string.IsNullOrWhiteSpace(item)) continue;
                        if (seen.Add(item)) merged.Add(item);
                    }
                }
                settings["ExcludedGames"] = merged.ToArray();

                string afterJson = Serializer.Serialize(settings);
                bool changed = !settingsFileExisted || !string.Equals(beforeJson, afterJson, StringComparison.Ordinal);
                string backupPath = string.Empty;
                if (changed)
                {
                    if (settingsFileExisted)
                    {
                        backupPath = BackupSettingsFile();
                    }
                    WriteAtomic(SettingsPath, afterJson);
                    Log("Settings written: " + SettingsPath + " (audioAssist=" + audioAssist.ToString() +
                        ", pulseAutoRouting=" + pulseAutoRouting.ToString() +
                        ", autoExcluded=" + autoExcluded.Count.ToString(CultureInfo.InvariantCulture) +
                        ", totalExcluded=" + merged.Count.ToString(CultureInfo.InvariantCulture) +
                        ", telemetry=" + telemetryExecutables.Count.ToString(CultureInfo.InvariantCulture) +
                        (backupPath.Length > 0 ? ", backup=" + backupPath : string.Empty) + ")");
                }
                else
                {
                    Log("Settings already up to date; no write needed.");
                }

                var newPreviousAuto = new List<string>(autoExcluded);
                state["configured"] = true;
                state["version"] = ReleaseLabel;
                state["auto_excluded"] = newPreviousAuto.ToArray();
                state["official_table_found"] = officialTable != null;
                state["telemetry"] = new Dictionary<string, object>
                {
                    { "enabled", telemetryEnabled },
                    { "executables", telemetryExecutables.ToArray() },
                    { "udp_port", telemetryUdpPort },
                    { "redline_percent", telemetryRedlinePercent },
                    { "redline_release_percent", telemetryRedlineReleasePercent },
                    { "top_gear", telemetryTopGear },
                    { "exclusions", telemetryExclusions.ToArray() }
                };
                state["last_configured_utc"] = DateTime.UtcNow.ToString("o", CultureInfo.InvariantCulture);
                if (!state.ContainsKey("first_configured_utc"))
                {
                    state["first_configured_utc"] = DateTime.UtcNow.ToString("o", CultureInfo.InvariantCulture);
                }
                WriteAtomic(StatePath, Serializer.Serialize(state));
                return true;
            }
            catch (Exception ex)
            {
                Log("EnsureConfig failed: " + ex);
                return false;
            }
        }

        private static void EnsureApex5RumbleEnabled(Dictionary<string, object> settings)
        {
            object calibrationsObj;
            if (!TryGetValue(settings, "ControllerCalibrations", out calibrationsObj)) return;
            var calibrations = calibrationsObj as Dictionary<string, object>;
            if (calibrations == null) return;
            object apex5Obj;
            if (!TryGetValue(calibrations, "apex5", out apex5Obj)) return;
            var apex5 = apex5Obj as Dictionary<string, object>;
            if (apex5 != null) apex5["EnableRumble"] = true;
        }

        private static string BackupSettingsFile()
        {
            string hash = Sha256Hex(SettingsPath);
            string stamp = DateTime.Now.ToString("yyyyMMdd-HHmmssfff", CultureInfo.InvariantCulture);
            string backup = SettingsPath + ".bak." + stamp + "." + hash.Substring(0, Math.Min(10, hash.Length));
            File.Copy(SettingsPath, backup, false);
            return backup;
        }

        private static string Sha256Hex(string path)
        {
            using (var sha = System.Security.Cryptography.SHA256.Create())
            using (var stream = File.OpenRead(path))
            {
                byte[] hash = sha.ComputeHash(stream);
                var sb = new StringBuilder(hash.Length * 2);
                foreach (byte b in hash) sb.Append(b.ToString("x2", CultureInfo.InvariantCulture));
                return sb.ToString();
            }
        }

        private static void WriteAtomic(string path, string content)
        {
            string temp = path + ".tmp." + Process.GetCurrentProcess().Id.ToString(CultureInfo.InvariantCulture);
            File.WriteAllText(temp, content, new UTF8Encoding(false));
            if (File.Exists(path))
            {
                File.Replace(temp, path, null, true);
            }
            else
            {
                File.Move(temp, path);
            }
        }

        private static Dictionary<string, object> LoadRoutesConfig()
        {
            string path = Path.Combine(DataDir, "pulse_routes.json");
            var routes = LoadDictionary(path);
            if (routes == null)
            {
                string alternate = Path.Combine(BaseDir, "pulse_routes.json");
                routes = LoadDictionary(alternate);
            }
            if (routes == null)
            {
                Log("pulse_routes.json not found or invalid; using built-in defaults.");
                routes = new Dictionary<string, object>(StringComparer.OrdinalIgnoreCase);
            }
            return routes;
        }

        private static object LoadOfficialTable()
        {
            string overridePath = Environment.GetEnvironmentVariable("APEX_PULSE_OFFICIAL_TABLE");
            var candidates = new List<string>();
            if (!string.IsNullOrWhiteSpace(overridePath))
            {
                candidates.Add(overridePath);
            }
            else
            {
                candidates.Add(@"C:\Program Files\Flydigi Space Station\Configs\Controller\Trigger\adapterTriggerGames.json");
                candidates.Add(@"C:\Program Files (x86)\Flydigi Space Station\Configs\Controller\Trigger\adapterTriggerGames.json");
            }
            foreach (string path in candidates)
            {
                try
                {
                    if (!File.Exists(path)) continue;
                    string json = File.ReadAllText(path, Encoding.UTF8);
                    object parsed = Serializer.DeserializeObject(json);
                    if (parsed is object[]) return parsed;
                }
                catch (Exception ex)
                {
                    Log("Official table unreadable at " + path + ": " + ex.Message);
                }
            }
            Log("Official trigger game table not found; official exclusions are limited.");
            return null;
        }

        private static List<Dictionary<string, object>> LoadAsbGames()
        {
            var result = new List<Dictionary<string, object>>();
            string path = Path.Combine(DataDir, "supported_games.json");
            var root = LoadDictionary(path);
            if (root == null) return result;
            object gamesObj;
            if (!TryGetValue(root, "games", out gamesObj)) return result;
            var games = gamesObj as object[];
            if (games == null) return result;
            foreach (object gameObj in games)
            {
                var game = gameObj as Dictionary<string, object>;
                if (game != null) result.Add(game);
            }
            return result;
        }

        private static HashSet<string> GetForceCommunityExeKeys(Dictionary<string, object> routes, object officialTableObj, List<Dictionary<string, object>> asbGames = null)
        {
            var keys = new HashSet<string>(StringComparer.OrdinalIgnoreCase);
            var titles = new HashSet<string>(StringComparer.OrdinalIgnoreCase);
            var forcedCommunity = GetStringList(routes, "force_community_executables");
            if (forcedCommunity == null) return keys;
            foreach (string item in forcedCommunity)
            {
                if (string.IsNullOrWhiteSpace(item)) continue;
                string trimmed = item.Trim();
                string key = ExeKey(trimmed);
                if (key.Length > 0) keys.Add(key);
                string title = Normalize(TrimCleanName(trimmed));
                if (title.Length > 0) titles.Add(title);
            }

            var officialTable = officialTableObj as object[];
            if (officialTable != null)
            {
                foreach (object entryObj in officialTable)
                {
                    var entry = entryObj as Dictionary<string, object>;
                    if (entry == null) continue;
                    var exes = GetOfficialExeNames(entry);
                    if (exes.Count == 0) continue;
                    string cleanName = TrimCleanName(GetString(entry, "EnGameName", string.Empty));
                    string cleanNative = TrimCleanName(GetString(entry, "GameName", string.Empty));
                    bool matched = (cleanName.Length > 0 && titles.Contains(Normalize(cleanName)))
                        || (cleanNative.Length > 0 && titles.Contains(Normalize(cleanNative)));
                    if (!matched)
                    {
                        foreach (string exe in exes)
                        {
                            if (keys.Contains(ExeKey(exe))) { matched = true; break; }
                        }
                    }
                    if (!matched) continue;
                    foreach (string exe in exes)
                    {
                        string key = ExeKey(exe);
                        if (key.Length > 0) keys.Add(key);
                    }
                }
            }

            if (asbGames != null)
            {
                foreach (var game in asbGames)
                {
                    string title = GetString(game, "title", string.Empty);
                    string normalized = GetString(game, "normalized", string.Empty);
                    var exes = new List<string>();
                    object exeListObj;
                    if (TryGetValue(game, "executables", out exeListObj))
                    {
                        exes = ToStringList(exeListObj);
                    }
                    bool matched = (title.Length > 0 && titles.Contains(Normalize(title)))
                        || (normalized.Length > 0 && titles.Contains(Normalize(normalized)));
                    if (!matched)
                    {
                        foreach (string exe in exes)
                        {
                            if (keys.Contains(ExeKey(exe))) { matched = true; break; }
                        }
                    }
                    if (!matched) continue;
                    foreach (string exe in exes)
                    {
                        string key = ExeKey(exe);
                        if (key.Length > 0) keys.Add(key);
                    }
                    if (normalized.Length > 0) keys.Add(ExeKey(normalized));
                    else if (title.Length > 0) keys.Add(ExeKey(title));
                }
            }
            return keys;
        }

        private static List<string> NormalizeTelemetryExecutables(
            List<string> rawExecutables,
            HashSet<string> forceCommunityKeys)
        {
            var result = new List<string>();
            var seen = new HashSet<string>(StringComparer.OrdinalIgnoreCase);
            if (rawExecutables == null) return result;
            foreach (string raw in rawExecutables)
            {
                if (string.IsNullOrWhiteSpace(raw)) continue;
                string name = raw.Trim().Trim('"').Trim();
                try
                {
                    if (name.IndexOf('\\') >= 0 || name.IndexOf('/') >= 0) name = Path.GetFileName(name);
                }
                catch { }
                name = name.Trim().Trim('"').Trim();
                if (name.Length == 0) continue;
                if (forceCommunityKeys != null && forceCommunityKeys.Contains(ExeKey(name))) continue;
                if (seen.Add(name)) result.Add(name);
            }
            return result;
        }

        private static void AddOfficialEntryAliases(
            HashSet<string> set,
            Dictionary<string, object> entry,
            List<string> exes,
            string gameName,
            string nativeName,
            List<Dictionary<string, object>> asbGames)
        {
            foreach (string exe in exes) AddExeVariants(set, exe);
            AddTitleVariants(set, gameName);
            AddTitleVariants(set, nativeName);

            var matchedGames = MatchAsbGames(entry, exes, asbGames);
            foreach (var game in matchedGames)
            {
                AddTitleVariants(set, GetString(game, "title", string.Empty));
                AddTitleVariants(set, GetString(game, "normalized", string.Empty));
                object exeListObj;
                if (TryGetValue(game, "executables", out exeListObj))
                {
                    foreach (string exe in ToStringList(exeListObj)) AddExeVariants(set, exe);
                }
                object steamIdObj;
                if (TryGetValue(game, "steamAppId", out steamIdObj))
                {
                    string steamId = ScalarToString(steamIdObj);
                    if (steamId.Length > 0 && steamId != "0") set.Add(steamId);
                }
            }
        }

        private static List<string> ComputeAutoExclusions(
            Dictionary<string, object> routes,
            object officialTableObj,
            List<Dictionary<string, object>> asbGames,
            HashSet<string> telemetryExeKeys,
            bool telemetryActive,
            out List<string> telemetryExclusions)
        {
            if (telemetryExeKeys == null) telemetryExeKeys = new HashSet<string>(StringComparer.OrdinalIgnoreCase);
            var exclusions = new HashSet<string>(StringComparer.OrdinalIgnoreCase);
            var telemetrySet = new HashSet<string>(StringComparer.OrdinalIgnoreCase);
            var forcedOfficial = GetStringList(routes, "forced_official_executables");
            var forceCommunityExes = GetForceCommunityExeKeys(routes, officialTableObj, asbGames);
            var forceCommunityTitles = new HashSet<string>(StringComparer.OrdinalIgnoreCase);
            var forcedCommunity = GetStringList(routes, "force_community_executables");
            if (forcedCommunity != null)
            {
                foreach (string item in forcedCommunity)
                {
                    if (string.IsNullOrWhiteSpace(item)) continue;
                    string trimmed = item.Trim();
                    string title = Normalize(TrimCleanName(trimmed));
                    if (title.Length > 0) forceCommunityTitles.Add(title);
                }
            }
            foreach (string telemetryKey in telemetryExeKeys)
            {
                if (forceCommunityExes.Contains(telemetryKey)) continue;
                AddExeVariants(telemetrySet, telemetryKey);
                if (!telemetryActive) AddExeVariants(exclusions, telemetryKey);
            }
            var forcedPassthrough = GetStringList(routes, "forced_passthrough_executables");
            if (forcedPassthrough != null)
            {
                foreach (string exe in forcedPassthrough) AddExeVariants(exclusions, exe);
            }

            var keywords = GetStringList(routes, "racing_name_keywords");
            if (keywords == null) keywords = new List<string>();
            for (int i = keywords.Count - 1; i >= 0; i--)
            {
                if (string.IsNullOrWhiteSpace(keywords[i])) keywords.RemoveAt(i);
            }

            var forcedOfficialExeKeys = new HashSet<string>(StringComparer.OrdinalIgnoreCase);
            if (forcedOfficial != null)
            {
                foreach (string exe in forcedOfficial)
                {
                    string key = ExeKey(exe);
                    if (key.Length > 0) forcedOfficialExeKeys.Add(key);
                }
            }

            var officialTable = officialTableObj as object[];
            var officialExeKeysInTable = new HashSet<string>(StringComparer.OrdinalIgnoreCase);
            if (officialTable != null)
            {
                foreach (object entryObj in officialTable)
                {
                    var entry = entryObj as Dictionary<string, object>;
                    if (entry == null) continue;
                    var exes = GetOfficialExeNames(entry);
                    foreach (string exe in exes) officialExeKeysInTable.Add(ExeKey(exe));
                }

                foreach (object entryObj in officialTable)
                {
                    var entry = entryObj as Dictionary<string, object>;
                    if (entry == null) continue;
                    var exes = GetOfficialExeNames(entry);
                    if (exes.Count == 0) continue;

                    string gameName = GetString(entry, "EnGameName", string.Empty);
                    string nativeName = GetString(entry, "GameName", string.Empty);
                    string cleanName = TrimCleanName(gameName);
                    string cleanNative = TrimCleanName(nativeName);
                    bool forceCommunity = false;
                    foreach (string exe in exes)
                    {
                        if (forceCommunityExes.Contains(ExeKey(exe))) { forceCommunity = true; break; }
                    }
                    if (!forceCommunity && cleanName.Length > 0 && forceCommunityTitles.Contains(Normalize(cleanName))) forceCommunity = true;
                    if (!forceCommunity && cleanNative.Length > 0 && forceCommunityTitles.Contains(Normalize(cleanNative))) forceCommunity = true;
                    if (forceCommunity) continue;

                    bool isTelemetryExe = false;
                    foreach (string exe in exes)
                    {
                        if (telemetryExeKeys.Contains(ExeKey(exe))) { isTelemetryExe = true; break; }
                    }
                    if (isTelemetryExe)
                    {
                        AddOfficialEntryAliases(telemetrySet, entry, exes, gameName, nativeName, asbGames);
                        if (!telemetryActive)
                        {
                            AddOfficialEntryAliases(exclusions, entry, exes, gameName, nativeName, asbGames);
                        }
                        continue;
                    }

                    string searchText = (gameName + " " + nativeName + " " + string.Join(" ", exes.ToArray())).ToLowerInvariant();
                    bool isRacing = false;
                    foreach (string keyword in keywords)
                    {
                        if (searchText.IndexOf(keyword, StringComparison.OrdinalIgnoreCase) >= 0)
                        {
                            isRacing = true;
                            break;
                        }
                    }
                    bool isForcedOfficial = false;
                    foreach (string exe in exes)
                    {
                        if (forcedOfficialExeKeys.Contains(ExeKey(exe))) { isForcedOfficial = true; break; }
                    }
                    if (!isRacing && !isForcedOfficial) continue;

                    AddOfficialEntryAliases(exclusions, entry, exes, gameName, nativeName, asbGames);
                }

                if (forcedOfficial != null)
                {
                    foreach (string exe in forcedOfficial)
                    {
                        string key = ExeKey(exe);
                        if (key.Length == 0) continue;
                        if (forceCommunityExes.Contains(key)) continue;
                        if (!officialExeKeysInTable.Contains(key)) continue;
                        if (telemetryExeKeys.Contains(key))
                        {
                            AddExeVariants(telemetrySet, exe);
                            if (!telemetryActive) AddExeVariants(exclusions, exe);
                            continue;
                        }
                        AddExeVariants(exclusions, exe);
                    }
                }
            }

            if (asbGames != null)
            {
                foreach (string telemetryKey in telemetryExeKeys)
                {
                    if (forceCommunityExes.Contains(telemetryKey)) continue;
                    string keyNorm = Normalize(telemetryKey);
                    foreach (var game in asbGames)
                    {
                        string title = GetString(game, "title", string.Empty);
                        string normalized = GetString(game, "normalized", string.Empty);
                        var gameExes = new List<string>();
                        object exeListObj;
                        if (TryGetValue(game, "executables", out exeListObj))
                        {
                            gameExes = ToStringList(exeListObj);
                        }
                        bool hit = (keyNorm.Length > 0 && Normalize(normalized) == keyNorm)
                            || (keyNorm.Length > 0 && Normalize(title) == keyNorm);
                        if (!hit)
                        {
                            foreach (string exe in gameExes)
                            {
                                if (string.Equals(ExeKey(exe), telemetryKey, StringComparison.OrdinalIgnoreCase)) { hit = true; break; }
                            }
                        }
                        if (!hit) continue;
                        if (forceCommunityTitles.Contains(Normalize(title)) || forceCommunityTitles.Contains(Normalize(normalized))) continue;
                        bool forcedGame = false;
                        foreach (string exe in gameExes)
                        {
                            if (forceCommunityExes.Contains(ExeKey(exe))) { forcedGame = true; break; }
                        }
                        if (forcedGame) continue;

                        AddTitleVariants(telemetrySet, title);
                        AddTitleVariants(telemetrySet, normalized);
                        foreach (string exe in gameExes) AddExeVariants(telemetrySet, exe);
                        object steamIdObj;
                        if (TryGetValue(game, "steamAppId", out steamIdObj))
                        {
                            string steamId = ScalarToString(steamIdObj);
                            if (steamId.Length > 0 && steamId != "0") telemetrySet.Add(steamId);
                        }
                        if (!telemetryActive)
                        {
                            AddTitleVariants(exclusions, title);
                            AddTitleVariants(exclusions, normalized);
                            foreach (string exe in gameExes) AddExeVariants(exclusions, exe);
                            if (TryGetValue(game, "steamAppId", out steamIdObj))
                            {
                                string steamId = ScalarToString(steamIdObj);
                                if (steamId.Length > 0 && steamId != "0") exclusions.Add(steamId);
                            }
                        }
                    }
                }
            }

            var sorted = new List<string>(exclusions);
            sorted.Sort(StringComparer.OrdinalIgnoreCase);
            telemetryExclusions = new List<string>(telemetrySet);
            telemetryExclusions.Sort(StringComparer.OrdinalIgnoreCase);
            return sorted;
        }

        private static List<Dictionary<string, object>> MatchAsbGames(
            Dictionary<string, object> officialEntry,
            List<string> officialExes,
            List<Dictionary<string, object>> asbGames)
        {
            var matched = new List<Dictionary<string, object>>();
            if (asbGames == null || asbGames.Count == 0) return matched;

            var officialTitleNorms = new HashSet<string>(StringComparer.OrdinalIgnoreCase);
            string enName = GetString(officialEntry, "EnGameName", string.Empty);
            string nativeName = GetString(officialEntry, "GameName", string.Empty);
            if (Normalize(TrimCleanName(enName)).Length > 0) officialTitleNorms.Add(Normalize(TrimCleanName(enName)));
            if (Normalize(TrimCleanName(nativeName)).Length > 0) officialTitleNorms.Add(Normalize(TrimCleanName(nativeName)));

            var officialExeKeys = new HashSet<string>(StringComparer.OrdinalIgnoreCase);
            foreach (string exe in officialExes) officialExeKeys.Add(ExeKey(exe));

            var officialSteamIds = new HashSet<string>(StringComparer.OrdinalIgnoreCase);
            string ids = GetString(officialEntry, "platform_game_ids", string.Empty);
            if (!string.IsNullOrWhiteSpace(ids))
            {
                foreach (string part in ids.Split(','))
                {
                    string trimmed = part.Trim();
                    if (trimmed.Length > 0) officialSteamIds.Add(trimmed);
                }
            }

            foreach (var game in asbGames)
            {
                bool hit = false;
                string titleNorm = Normalize(GetString(game, "title", string.Empty));
                string storedNorm = Normalize(GetString(game, "normalized", string.Empty));
                if (titleNorm.Length > 0 && officialTitleNorms.Contains(titleNorm)) hit = true;
                if (!hit && storedNorm.Length > 0 && officialTitleNorms.Contains(storedNorm)) hit = true;

                if (!hit)
                {
                    object exeListObj;
                    if (TryGetValue(game, "executables", out exeListObj))
                    {
                        foreach (string exe in ToStringList(exeListObj))
                        {
                            if (officialExeKeys.Contains(ExeKey(exe))) { hit = true; break; }
                        }
                    }
                }
                if (!hit)
                {
                    object steamIdObj;
                    if (TryGetValue(game, "steamAppId", out steamIdObj))
                    {
                        string steamId = ScalarToString(steamIdObj);
                        if (steamId.Length > 0 && officialSteamIds.Contains(steamId)) hit = true;
                    }
                }
                if (hit) matched.Add(game);
            }
            return matched;
        }

        private static List<string> GetOfficialExeNames(Dictionary<string, object> entry)
        {
            var result = new List<string>();
            var seen = new HashSet<string>(StringComparer.OrdinalIgnoreCase);
            string processName = GetString(entry, "ProcessGameName", string.Empty);
            string exeName = GetString(entry, "ExeName", string.Empty);
            AddName(result, seen, processName);
            AddName(result, seen, exeName);
            object namesObj;
            if (TryGetValue(entry, "ProcessGameNames", out namesObj))
            {
                foreach (string name in ToStringList(namesObj)) AddName(result, seen, name);
            }
            return result;
        }

        private static void AddName(List<string> result, HashSet<string> seen, string raw)
        {
            if (string.IsNullOrWhiteSpace(raw)) return;
            string trimmed = raw.Trim().Trim('"');
            if (trimmed.Length == 0) return;
            if (seen.Add(trimmed)) result.Add(trimmed);
        }

        private static void AddExeVariants(HashSet<string> set, string raw)
        {
            if (string.IsNullOrWhiteSpace(raw)) return;
            string name = raw.Trim().Trim('"');
            try
            {
                if (name.IndexOf('\\') >= 0 || name.IndexOf('/') >= 0) name = Path.GetFileName(name);
            }
            catch { }
            if (name.Length == 0) return;
            set.Add(name);
            if (name.EndsWith(".exe", StringComparison.OrdinalIgnoreCase))
            {
                string stem = name.Substring(0, name.Length - 4);
                if (stem.Length > 0) set.Add(stem);
            }
            else
            {
                set.Add(name + ".exe");
            }
        }

        private static void AddTitleVariants(HashSet<string> set, string raw)
        {
            if (string.IsNullOrWhiteSpace(raw)) return;
            string trimmed = raw.Trim();
            if (trimmed.Length == 0) return;
            set.Add(trimmed);
            string clean = TrimCleanName(trimmed);
            if (clean.Length > 0 && !string.Equals(clean, trimmed, StringComparison.Ordinal)) set.Add(clean);
            string norm = Normalize(clean);
            if (norm.Length > 0) set.Add(norm);
        }

        private static string TrimCleanName(string name)
        {
            if (string.IsNullOrWhiteSpace(name)) return string.Empty;
            var sb = new StringBuilder(name.Length);
            foreach (char ch in name)
            {
                if (ch == '\u2122' || ch == '\u00AE' || ch == '\u00A9') continue;
                sb.Append(ch);
            }
            return sb.ToString().Trim();
        }

        private static string ExeKey(string raw)
        {
            if (string.IsNullOrWhiteSpace(raw)) return string.Empty;
            string name = raw.Trim().Trim('"');
            try
            {
                if (name.IndexOf('\\') >= 0 || name.IndexOf('/') >= 0) name = Path.GetFileName(name);
            }
            catch { }
            if (name.EndsWith(".exe", StringComparison.OrdinalIgnoreCase)) name = name.Substring(0, name.Length - 4);
            return name.ToLowerInvariant();
        }

        private static string Normalize(string input)
        {
            if (string.IsNullOrWhiteSpace(input)) return string.Empty;
            var sb = new StringBuilder(input.Length);
            foreach (char ch in input)
            {
                if (char.IsLetterOrDigit(ch)) sb.Append(char.ToLowerInvariant(ch));
            }
            return sb.ToString();
        }

        private static Dictionary<string, object> LoadDictionary(string path)
        {
            try
            {
                if (!File.Exists(path)) return null;
                string json = File.ReadAllText(path, Encoding.UTF8);
                if (string.IsNullOrWhiteSpace(json)) return null;
                return Serializer.DeserializeObject(json) as Dictionary<string, object>;
            }
            catch (Exception ex)
            {
                Log("Failed to read JSON " + path + ": " + ex.Message);
                return null;
            }
        }

        private static bool TryGetValue(Dictionary<string, object> dict, string key, out object value)
        {
            value = null;
            if (dict == null || string.IsNullOrEmpty(key)) return false;
            if (dict.TryGetValue(key, out value)) return true;
            foreach (var pair in dict)
            {
                if (string.Equals(pair.Key, key, StringComparison.OrdinalIgnoreCase))
                {
                    value = pair.Value;
                    return true;
                }
            }
            return false;
        }

        private static string GetString(Dictionary<string, object> dict, string key, string fallback)
        {
            object value;
            if (!TryGetValue(dict, key, out value) || value == null) return fallback;
            string text = value as string;
            if (text != null) return text;
            return Convert.ToString(value, CultureInfo.InvariantCulture);
        }

        private static string ScalarToString(object value)
        {
            if (value == null) return string.Empty;
            string text = value as string;
            if (text != null) return text.Trim();
            return Convert.ToString(value, CultureInfo.InvariantCulture);
        }

        private static bool GetBool(Dictionary<string, object> dict, string key, bool fallback)
        {
            object value;
            if (!TryGetValue(dict, key, out value) || value == null) return fallback;
            if (value is bool) return (bool)value;
            bool parsed;
            if (bool.TryParse(Convert.ToString(value, CultureInfo.InvariantCulture), out parsed)) return parsed;
            return fallback;
        }

        private static int GetInt(Dictionary<string, object> dict, string key, int fallback)
        {
            object value;
            if (!TryGetValue(dict, key, out value) || value == null) return fallback;
            if (value is int) return (int)value;
            if (value is long) return (int)(long)value;
            if (value is decimal) return (int)(decimal)value;
            if (value is double) return (int)(double)value;
            int parsed;
            if (int.TryParse(Convert.ToString(value, CultureInfo.InvariantCulture),
                NumberStyles.Integer, CultureInfo.InvariantCulture, out parsed)) return parsed;
            return fallback;
        }

        private static List<string> GetStringList(Dictionary<string, object> dict, string key)
        {
            object value;
            if (!TryGetValue(dict, key, out value) || value == null) return null;
            return ToStringList(value);
        }

        private static List<string> ToStringList(object value)
        {
            var result = new List<string>();
            if (value == null) return result;
            var single = value as string;
            if (single != null)
            {
                result.Add(single);
                return result;
            }
            var array = value as object[];
            if (array != null)
            {
                foreach (object item in array)
                {
                    if (item != null) result.Add(ScalarToString(item));
                }
                return result;
            }
            var enumerable = value as IEnumerable;
            if (enumerable != null)
            {
                foreach (object item in enumerable)
                {
                    if (item != null) result.Add(ScalarToString(item));
                }
            }
            return result;
        }

        private static void Log(string message)
        {
            try
            {
                Directory.CreateDirectory(Path.GetDirectoryName(LogPath));
                string line = DateTime.Now.ToString("yyyy-MM-dd HH:mm:ss.fff", CultureInfo.InvariantCulture) + " " + message;
                File.AppendAllText(LogPath, line + "\r\n", new UTF8Encoding(false));
            }
            catch { }
        }
    }
}
