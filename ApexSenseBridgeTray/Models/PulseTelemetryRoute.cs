using System;
using System.Collections;
using System.Collections.Generic;
using System.Globalization;
using System.IO;
using System.Web.Script.Serialization;

namespace ApexSenseBridgeTray.Models
{
    // Forza Data Out telemetry route published by the Pulse launcher in
    // pulse_state.json. The Tray never builds its own defaults for the route:
    // a missing or corrupt state file disables telemetry routing and falls
    // back to the normal engine arguments.
    public sealed class PulseTelemetryRoute
    {
        public const int DefaultUdpPort = 5301;
        public const int DefaultRedlinePercent = 92;
        public const int DefaultRedlineReleasePercent = 85;
        public const int MaxTopGear = 12;

        public bool Enabled { get; set; }
        public List<string> Executables { get; set; }
        public List<string> Exclusions { get; set; }
        public int UdpPort { get; set; }
        public int RedlinePercent { get; set; }
        public int RedlineReleasePercent { get; set; }
        public int TopGear { get; set; }

        public PulseTelemetryRoute()
        {
            Enabled = false;
            Executables = new List<string>();
            Exclusions = new List<string>();
            UdpPort = DefaultUdpPort;
            RedlinePercent = DefaultRedlinePercent;
            RedlineReleasePercent = DefaultRedlineReleasePercent;
            TopGear = 0;
        }

        public bool Matches(string fileName, string exeTitle)
        {
            if (Executables == null || Executables.Count == 0) return false;
            string fileKey = NormalizeExecutableName(fileName);
            string titleKey = NormalizeExecutableName(exeTitle);
            if (fileKey.Length == 0 && titleKey.Length == 0) return false;
            foreach (var raw in Executables)
            {
                string entry = NormalizeExecutableName(raw);
                if (entry.Length == 0) continue;
                if ((fileKey.Length > 0 && string.Equals(entry, fileKey, StringComparison.OrdinalIgnoreCase)) ||
                    (titleKey.Length > 0 && string.Equals(entry, titleKey, StringComparison.OrdinalIgnoreCase)))
                {
                    return true;
                }
            }
            return false;
        }

        internal static string NormalizeExecutableName(string value)
        {
            if (string.IsNullOrWhiteSpace(value)) return string.Empty;
            var trimmed = value.Trim().Trim('"').Trim();
            if (trimmed.Length == 0) return string.Empty;
            try
            {
                var fileName = Path.GetFileName(trimmed);
                if (!string.IsNullOrWhiteSpace(fileName)) trimmed = fileName;
            }
            catch
            {
            }
            trimmed = trimmed.Trim().Trim('"').Trim();
            if (trimmed.EndsWith(".exe", StringComparison.OrdinalIgnoreCase))
                trimmed = trimmed.Substring(0, trimmed.Length - 4);
            return trimmed.Trim();
        }

        public static PulseTelemetryRoute ParsePulseTelemetry(string json)
        {
            var route = new PulseTelemetryRoute();
            if (string.IsNullOrWhiteSpace(json)) return route;
            try
            {
                var state = new JavaScriptSerializer().Deserialize<Dictionary<string, object>>(json);
                if (state == null) return route;

                object telemetryValue = null;
                foreach (var entry in state)
                {
                    if (string.Equals(entry.Key, "telemetry", StringComparison.OrdinalIgnoreCase))
                    {
                        telemetryValue = entry.Value;
                        break;
                    }
                }
                var block = telemetryValue as Dictionary<string, object>;
                if (block == null) return route;

                object enabled;
                if (TryGetValue(block, "enabled", out enabled) && enabled != null)
                {
                    if (enabled is bool) route.Enabled = (bool)enabled;
                    else
                    {
                        bool parsed;
                        if (bool.TryParse(Convert.ToString(enabled, CultureInfo.InvariantCulture), out parsed))
                            route.Enabled = parsed;
                    }
                }

                object executables;
                if (TryGetValue(block, "executables", out executables) &&
                    executables != null && !(executables is string))
                {
                    var items = executables as IEnumerable;
                    if (items != null)
                    {
                        foreach (var item in items)
                        {
                            var name = Convert.ToString(item, CultureInfo.InvariantCulture);
                            if (!string.IsNullOrWhiteSpace(name)) route.Executables.Add(name.Trim());
                        }
                    }
                }

                object port;
                if (TryGetValue(block, "udp_port", out port))
                {
                    int parsedPort;
                    if (TryParseInt(port, out parsedPort) && parsedPort >= 1 && parsedPort <= 65535)
                        route.UdpPort = parsedPort;
                }

                object redline;
                if (TryGetValue(block, "redline_percent", out redline))
                {
                    int parsedRedline;
                    if (TryParseInt(redline, out parsedRedline) && parsedRedline >= 0 && parsedRedline <= 100)
                        route.RedlinePercent = parsedRedline;
                }

                object release;
                if (TryGetValue(block, "redline_release_percent", out release))
                {
                    int parsedRelease;
                    if (TryParseInt(release, out parsedRelease) && parsedRelease >= 0 && parsedRelease <= 100)
                        route.RedlineReleasePercent = parsedRelease;
                }

                object exclusions;
                if (TryGetValue(block, "exclusions", out exclusions) &&
                    exclusions != null && !(exclusions is string))
                {
                    var items = exclusions as IEnumerable;
                    if (items != null)
                    {
                        foreach (var item in items)
                        {
                            var name = Convert.ToString(item, CultureInfo.InvariantCulture);
                            if (!string.IsNullOrWhiteSpace(name)) route.Exclusions.Add(name.Trim());
                        }
                    }
                }

                object topGear;
                if (TryGetValue(block, "top_gear", out topGear))
                {
                    int parsedGear;
                    if (TryParseInt(topGear, out parsedGear) && parsedGear >= 0 && parsedGear <= MaxTopGear)
                        route.TopGear = parsedGear;
                }

                if (route.RedlineReleasePercent > route.RedlinePercent)
                    route.RedlineReleasePercent = route.RedlinePercent;
            }
            catch
            {
                return new PulseTelemetryRoute();
            }
            return route;
        }

        private static bool TryGetValue(Dictionary<string, object> dict, string key, out object value)
        {
            foreach (var entry in dict)
            {
                if (string.Equals(entry.Key, key, StringComparison.OrdinalIgnoreCase))
                {
                    value = entry.Value;
                    return true;
                }
            }
            value = null;
            return false;
        }

        private static bool TryParseInt(object value, out int result)
        {
            result = 0;
            if (value == null) return false;
            if (value is int) { result = (int)value; return true; }
            if (value is long)
            {
                long parsed = (long)value;
                if (parsed < int.MinValue || parsed > int.MaxValue) return false;
                result = (int)parsed;
                return true;
            }
            if (value is decimal)
            {
                try { result = (int)(decimal)value; return true; }
                catch { return false; }
            }
            if (value is double)
            {
                double parsed = (double)value;
                if (double.IsNaN(parsed) || parsed < int.MinValue || parsed > int.MaxValue) return false;
                result = (int)parsed;
                return true;
            }
            var text = value as string;
            if (text != null)
                return int.TryParse(text, NumberStyles.Integer, CultureInfo.InvariantCulture, out result);
            return false;
        }
    }
}
