#include "platform/SpaceStationProcesses.h"

#include <algorithm>
#include <array>
#include <string>
#include <string_view>
#include <vector>

namespace asb::platform {
namespace {

struct KnownProcess {
    std::wstring_view compactName;
    std::string_view displayName;
};

constexpr std::array<KnownProcess, 2> kKnownProcesses{{
    {L"spacestationservice", "SpaceStationService.exe"},
    {L"flydigispacestation", "Flydigi Space Station"},
}};

wchar_t lowerAscii(wchar_t value) noexcept {
    return value >= L'A' && value <= L'Z'
               ? static_cast<wchar_t>(value - L'A' + L'a')
               : value;
}

std::wstring normalizedCompactName(std::wstring_view executableName) {
    const auto slash = executableName.find_last_of(L"\\/");
    std::wstring_view base = slash == std::wstring_view::npos
                                 ? executableName
                                 : executableName.substr(slash + 1);
    while (!base.empty() && (base.front() == L' ' || base.front() == L'\t')) {
        base.remove_prefix(1);
    }
    while (!base.empty() && (base.back() == L' ' || base.back() == L'\t')) {
        base.remove_suffix(1);
    }
    std::wstring compact;
    compact.reserve(base.size());
    for (const wchar_t ch : base) {
        const wchar_t lower = lowerAscii(ch);
        if (lower == L' ' || lower == L'\t') continue;
        compact.push_back(lower);
    }
    if (compact.size() > 4 &&
        compact.compare(compact.size() - 4, 4, L".exe") == 0) {
        compact.resize(compact.size() - 4);
    }
    return compact;
}

} // namespace

bool isSpaceStationProcessName(std::wstring_view executableName) {
    const auto compact = normalizedCompactName(executableName);
    if (compact.empty()) return false;
    return std::any_of(
        kKnownProcesses.begin(), kKnownProcesses.end(),
        [&compact](const KnownProcess& known) {
            return compact == known.compactName;
        });
}

std::vector<std::string> findSpaceStationProcesses(
    const std::vector<std::wstring>& runningExecutables) {
    std::vector<std::string> found;
    for (const auto& known : kKnownProcesses) {
        const bool running = std::any_of(
            runningExecutables.begin(), runningExecutables.end(),
            [&known](const std::wstring& name) {
                return normalizedCompactName(name) == known.compactName;
            });
        if (running) found.emplace_back(known.displayName);
    }
    return found;
}

std::string spaceStationProcessWarning(const std::vector<std::string>& processes) {
    if (processes.empty()) return {};
    std::string joined;
    for (const auto& process : processes) {
        if (!joined.empty()) joined += ", ";
        joined += process;
    }
    return "WARNING: Flydigi Space Station is running (" + joined +
           "). It can compete with ApexSenseBridge for trigger and grip "
           "control. Forza telemetry will continue, but close Space Station if "
           "triggers or grip vibration behave erratically.";
}

} // namespace asb::platform
