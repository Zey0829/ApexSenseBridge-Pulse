using System;
using System.Collections.Generic;
using System.Globalization;

namespace ApexSenseBridgeTray.Services
{
    internal static class ControllerSelection
    {
        // A single controller must still persist its key so model-specific
        // settings (such as the Forza telemetry grip calibration) resolve.
        internal static string DefaultKeyToPersist(
            string savedKey,
            IList<DetectedController> controllers,
            DetectedController selected)
        {
            if (controllers == null || controllers.Count == 0) return null;
            if (!string.IsNullOrEmpty(savedKey))
            {
                foreach (var controller in controllers)
                {
                    if (string.Equals(controller.Key, savedKey, StringComparison.Ordinal))
                        return null;
                }
            }
            if (selected == null || !ControllerDetectionService.IsApexModel(selected.Model))
                return null;
            return selected.Key;
        }

        internal static string DeviceIndexArgument(string selectedKey)
        {
            return DeviceIndexArgument(selectedKey, ControllerDetectionService.ReadCandidate);
        }

        internal static string DeviceIndexArgument(string selectedKey, ControllerDetectionService.CandidateReader reader)
        {
            if (string.IsNullOrEmpty(selectedKey)) return string.Empty;
            string candidate;
            if (reader(out candidate) != ControllerDetectionService.Ambiguous) return string.Empty;
            var fingerprints = ControllerDetectionService.SplitCandidates(candidate);
            for (int i = 0; i < fingerprints.Length; i++)
                if (string.Equals(ControllerDetectionService.KeyOf(fingerprints[i]), selectedKey, System.StringComparison.Ordinal))
                    return " " + i.ToString(CultureInfo.InvariantCulture);
            return string.Empty;
        }
    }
}
