using ApexSenseBridgeTray.Common;
using System;
using System.Diagnostics;

namespace ApexSenseBridgeTray.Services
{
    /// <summary>
    /// The Flydigi Space Station window should not stay open while the
    /// community bridge owns the controller. It is closed gracefully (WM_CLOSE)
    /// before a detected game session starts; it is never terminated by PID.
    /// </summary>
    internal static class SpaceStationCoordinator
    {
        private const int CloseWaitMilliseconds = 1500;

        internal static bool CloseUiIfRunning()
        {
            bool requestedClose = false;
            Process[] processes;
            try
            {
                processes = Process.GetProcesses();
            }
            catch (Exception ex)
            {
                Log("[SpaceStationCoordinator] " + ex.Message);
                return false;
            }

            foreach (var process in processes)
            {
                using (process)
                {
                    try
                    {
                        if (process.HasExited) continue;
                        if (!IsSpaceStationUiProcess(process.ProcessName)) continue;
                        if (process.MainWindowHandle == IntPtr.Zero) continue;
                        string title = process.MainWindowTitle ?? string.Empty;
                        if (!process.CloseMainWindow()) continue;
                        requestedClose = true;
                        Log("Requested a graceful close of Flydigi Space Station (PID " + process.Id +
                            ", window '" + title + "') before starting the community bridge.");
                        if (!process.WaitForExit(CloseWaitMilliseconds))
                        {
                            Log("Flydigi Space Station did not exit within " + CloseWaitMilliseconds +
                                " ms. It was left running and not terminated.");
                        }
                    }
                    catch (Exception ex)
                    {
                        Log("[SpaceStationCoordinator] " + ex.Message);
                    }
                }
            }
            return requestedClose;
        }

        internal static bool IsSpaceStationUiProcess(string processName)
        {
            if (string.IsNullOrWhiteSpace(processName)) return false;
            if (processName.IndexOf("SpaceStationService", StringComparison.OrdinalIgnoreCase) >= 0) return false;
            return processName.IndexOf("Flydigi Space Station", StringComparison.OrdinalIgnoreCase) >= 0 ||
                   string.Equals(processName, "Flydigi SpaceStation", StringComparison.OrdinalIgnoreCase);
        }

        private static void Log(string message)
        {
            try { AppLog.WriteLine("tray_detection.log", message); } catch { }
        }
    }
}
