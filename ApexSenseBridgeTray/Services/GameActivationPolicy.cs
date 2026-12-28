using ApexSenseBridgeTray.Models;

namespace ApexSenseBridgeTray.Services
{
    public static class GameActivationPolicy
    {
        public static bool ShouldActivate(
            SupportedGame game,
            TraySettings settings,
            string executableTitle,
            string folderName,
            string fileName)
        {
            if (game == null || settings == null) return false;

            if (IsExcluded(
                game, settings, executableTitle, folderName, fileName))
            {
                return false;
            }

            bool fixApplied = settings.IsManualFixAllowed(game.Normalized);
            return (settings.TriggerOnAdaptiveTriggers && game.AdaptiveTriggers &&
                    (fixApplied || !game.AdaptiveTriggersManualFix)) ||
                   (settings.TriggerOnHapticFeedback && game.HapticFeedback &&
                    (fixApplied || !game.HapticFeedbackManualFix));
        }

        public static bool IsTelemetryActive(
            TraySettings settings,
            PulseTelemetryRoute telemetry)
        {
            return settings != null &&
                   settings.AutoDetectGames &&
                   settings.PulseAutoRouting &&
                   settings.PulseTelemetryRouting &&
                   telemetry != null &&
                   telemetry.Enabled &&
                   telemetry.Executables != null &&
                   telemetry.Executables.Count > 0;
        }

        public static bool IsTelemetryControllerSupported(string controllerStatus)
        {
            return string.Equals(controllerStatus, "apex4", System.StringComparison.OrdinalIgnoreCase) ||
                   string.Equals(controllerStatus, "apex5", System.StringComparison.OrdinalIgnoreCase);
        }

        public static bool IsTelemetryRoute(
            TraySettings settings,
            PulseTelemetryRoute telemetry,
            string fileName,
            string exeTitle,
            string controllerStatus = null)
        {
            if (controllerStatus != null && !IsTelemetryControllerSupported(controllerStatus))
            {
                return false;
            }
            return IsTelemetryActive(settings, telemetry) &&
                   telemetry.Matches(fileName, exeTitle);
        }

        public static bool IsExcludedByUser(
            TraySettings settings,
            SupportedGame game,
            string executableTitle,
            string folderName,
            string fileName)
        {
            if (settings == null) return false;
            if (game != null &&
                (settings.IsGameExcluded(game.Normalized) || settings.IsGameExcluded(game.Title)))
            {
                return true;
            }
            return settings.IsGameExcluded(executableTitle) ||
                   settings.IsGameExcluded(folderName) ||
                   settings.IsGameExcluded(fileName) ||
                   (game != null && game.SteamAppIdVerified && game.SteamAppId > 0 &&
                    settings.IsGameExcluded(game.SteamAppId.ToString()));
        }

        public static bool CanToggleManualFix(SupportedGame game, bool isExcluded)
        {
            return game != null && game.RequiresManualFix && !isExcluded;
        }

        public static bool IsBlockedByManualFix(
            SupportedGame game,
            TraySettings settings,
            string executableTitle,
            string folderName,
            string fileName)
        {
            if (game == null || settings == null) return false;
            if (IsExcluded(
                game, settings, executableTitle, folderName, fileName)) return false;
            if (settings.IsManualFixAllowed(game.Normalized)) return false;

            bool requestedManualFeature =
                (settings.TriggerOnAdaptiveTriggers && game.AdaptiveTriggers &&
                 game.AdaptiveTriggersManualFix) ||
                (settings.TriggerOnHapticFeedback && game.HapticFeedback &&
                 game.HapticFeedbackManualFix);
            bool requestedReadyFeature =
                (settings.TriggerOnAdaptiveTriggers && game.AdaptiveTriggers &&
                 !game.AdaptiveTriggersManualFix) ||
                (settings.TriggerOnHapticFeedback && game.HapticFeedback &&
                 !game.HapticFeedbackManualFix);

            return requestedManualFeature && !requestedReadyFeature;
        }

        private static bool IsExcluded(
            SupportedGame game,
            TraySettings settings,
            string executableTitle,
            string folderName,
            string fileName)
        {
            return IsExcludedByUser(settings, game, executableTitle, folderName, fileName);
        }
    }
}
