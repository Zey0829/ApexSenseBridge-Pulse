#pragma once

#include <string>
#include <string_view>
#include <vector>

namespace asb::platform {

[[nodiscard]] bool isSpaceStationProcessName(std::wstring_view executableName);

[[nodiscard]] std::vector<std::string> findSpaceStationProcesses(
    const std::vector<std::wstring>& runningExecutables);

[[nodiscard]] std::string spaceStationProcessWarning(
    const std::vector<std::string>& processes);

} // namespace asb::platform
