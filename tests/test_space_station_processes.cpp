#ifdef NDEBUG
#undef NDEBUG
#endif

#include "platform/SpaceStationProcesses.h"

#include <cassert>
#include <iostream>
#include <string>
#include <vector>

namespace {

using asb::platform::findSpaceStationProcesses;
using asb::platform::isSpaceStationProcessName;
using asb::platform::spaceStationProcessWarning;

void testNameMatching() {
    assert(isSpaceStationProcessName(L"SpaceStationService.exe"));
    assert(isSpaceStationProcessName(L"spacestationservice.exe"));
    assert(isSpaceStationProcessName(L"SPACESTATIONSERVICE.EXE"));
    assert(isSpaceStationProcessName(L"SpaceStationService"));

    assert(isSpaceStationProcessName(L"Flydigi Space Station"));
    assert(isSpaceStationProcessName(L"Flydigi Space Station.exe"));
    assert(isSpaceStationProcessName(L"flydigi space station.exe"));
    assert(isSpaceStationProcessName(L"FlydigiSpaceStation"));
    assert(isSpaceStationProcessName(L"FlydigiSpaceStation.exe"));
    assert(isSpaceStationProcessName(L"flydigispacestation.exe"));

    // Paths are reduced to the executable name.
    assert(isSpaceStationProcessName(
        L"C:\\Program Files\\Flydigi Space Station\\SpaceStationService.exe"));
    assert(isSpaceStationProcessName(
        L"D:/Apps/Flydigi Space Station/FlydigiSpaceStation.exe"));

    assert(!isSpaceStationProcessName(L""));
    assert(!isSpaceStationProcessName(L"notepad.exe"));
    assert(!isSpaceStationProcessName(L"SpaceStation.exe"));
    assert(!isSpaceStationProcessName(L"FlydigiSpaceStationHelper.exe"));
    assert(!isSpaceStationProcessName(L"FlydigiStudio.exe"));
    assert(!isSpaceStationProcessName(L"ApexSenseBridge.exe"));
}

void testFindMatchingProcesses() {
    const std::vector<std::wstring> running{
        L"explorer.exe",
        L"SpaceStationService.exe",
        L"notepad.exe",
    };
    const auto found = findSpaceStationProcesses(running);
    assert(found.size() == 1);
    assert(found[0] == "SpaceStationService.exe");

    const std::vector<std::wstring> all{
        L"explorer.exe",
        L"Flydigi Space Station.exe",
        L"SpaceStationService.exe",
        L"FlydigiSpaceStation.exe",
    };
    const auto allFound = findSpaceStationProcesses(all);
    assert(allFound.size() == 2);
    assert(allFound[0] == "SpaceStationService.exe");
    assert(allFound[1] == "Flydigi Space Station");

    const std::vector<std::wstring> unrelated{L"explorer.exe", L"steam.exe"};
    assert(findSpaceStationProcesses(unrelated).empty());
    assert(findSpaceStationProcesses({}).empty());
}

void testWarningText() {
    assert(spaceStationProcessWarning({}).empty());

    const auto warning =
        spaceStationProcessWarning({"SpaceStationService.exe"});
    assert(!warning.empty());
    assert(warning.find("WARNING") != std::string::npos);
    assert(warning.find("SpaceStationService.exe") != std::string::npos);
    assert(warning.find("Space Station") != std::string::npos);
    assert(warning.find("Forza telemetry will continue") != std::string::npos);

    const auto both = spaceStationProcessWarning(
        {"SpaceStationService.exe", "Flydigi Space Station"});
    assert(both.find("SpaceStationService.exe") != std::string::npos);
    assert(both.find("Flydigi Space Station") != std::string::npos);
}

} // namespace

int main() {
    testNameMatching();
    testFindMatchingProcesses();
    testWarningText();
    std::cout << "space station process tests passed\n";
    return 0;
}
