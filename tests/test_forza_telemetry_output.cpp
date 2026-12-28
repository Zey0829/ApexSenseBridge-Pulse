#ifdef NDEBUG
#undef NDEBUG
#endif

#include "telemetry/ForzaTelemetry.h"

#include <cassert>
#include <iostream>
#include <string>
#include <vector>

namespace {

using asb::telemetry::ForzaTelemetryConfig;
using asb::telemetry::ForzaTelemetryRuntimeStats;
using asb::telemetry::formatForzaTelemetryStartup;
using asb::telemetry::formatForzaTelemetrySummary;
using asb::telemetry::forzaTelemetryUsage;
using asb::telemetry::parseForzaTelemetryArguments;

bool parse(std::vector<std::string> arguments, ForzaTelemetryConfig& config,
           std::string& error) {
    std::vector<char*> argv;
    argv.reserve(arguments.size() + 1);
    argv.push_back(const_cast<char*>("ApexSenseBridge"));
    for (auto& argument : arguments) {
        argv.push_back(argument.data());
    }
    return parseForzaTelemetryArguments(static_cast<int>(argv.size()),
                                        argv.data(), config, error);
}

void testDefaultsAndUsage() {
    ForzaTelemetryConfig config{};
    std::string error;
    const std::vector<std::string> args{"forza-telemetry"};
    assert(parse(args, config, error));
    assert(error.empty());
    assert(!config.deviceIndex);
    assert(config.port == 5301);
    assert(config.seconds == 0);
    assert(config.telemetryTimeoutMs == 500);
    assert(config.redlinePercent == 92);
    assert(config.redlineReleasePercent == 85);
    assert(config.redlineStrength == 120);
    assert(config.redlineFrequency == 40);
    assert(config.shiftMs == 50);
    assert(config.slipThreshold == 0.5);
    assert(config.slipFull == 1.5);
    assert(config.grip);
    assert(config.gripMax == 140);
    assert(config.topGear == 0);
    assert(!config.sessionOwnerPid);
    assert(config.sessionToken.empty());

    const auto usage = forzaTelemetryUsage();
    for (const char* option :
         {"forza-telemetry", "--port", "--seconds", "--telemetry-timeout-ms",
          "--redline-percent", "--redline-release-percent", "--redline-strength",
          "--redline-frequency", "--shift-ms", "--slip-threshold", "--slip-full",
          "--grip", "--grip-max", "--top-gear", "--session-token",
          "--session-owner-pid"}) {
        assert(usage.find(option) != std::string::npos);
    }
    assert(usage.find("5301") != std::string::npos);
    assert(usage.find("500") != std::string::npos);
    assert(usage.find("92") != std::string::npos);
    assert(usage.find("85") != std::string::npos);
    assert(usage.find("120") != std::string::npos);
    assert(usage.find("140") != std::string::npos);
    assert(usage.find("127.0.0.1") != std::string::npos);
}

void testAllOptions() {
    ForzaTelemetryConfig config{};
    std::string error;
    const std::vector<std::string> args{
        "forza-telemetry",
        "1",
        "--port", "5302",
        "--seconds", "30",
        "--telemetry-timeout-ms", "750",
        "--redline-percent", "90",
        "--redline-release-percent", "80",
        "--redline-strength", "100",
        "--redline-frequency", "25",
        "--shift-ms", "40",
        "--slip-threshold", "0.25",
        "--slip-full", "1.25",
        "--grip", "off",
        "--grip-max", "99",
        "--top-gear", "6",
        "--session-token", "0123456789abcdef0123456789ABCDEF",
        "--session-owner-pid", "4321",
    };
    assert(parse(args, config, error));
    assert(config.deviceIndex == 1);
    assert(config.port == 5302);
    assert(config.seconds == 30);
    assert(config.telemetryTimeoutMs == 750);
    assert(config.redlinePercent == 90);
    assert(config.redlineReleasePercent == 80);
    assert(config.redlineStrength == 100);
    assert(config.redlineFrequency == 25);
    assert(config.shiftMs == 40);
    assert(config.slipThreshold == 0.25);
    assert(config.slipFull == 1.25);
    assert(!config.grip);
    assert(config.gripMax == 99);
    assert(config.topGear == 6);
    assert(config.sessionToken == "0123456789abcdef0123456789ABCDEF");
    assert(config.sessionOwnerPid == 4321U);
}

void testInvalidArguments() {
    const std::vector<std::vector<std::string>> badCases{
        {"forza-telemetry", "--port", "0"},
        {"forza-telemetry", "--port", "65536"},
        {"forza-telemetry", "--port", "abc"},
        {"forza-telemetry", "--seconds", "-1"},
        {"forza-telemetry", "--seconds", "86401"},
        {"forza-telemetry", "--telemetry-timeout-ms", "49"},
        {"forza-telemetry", "--telemetry-timeout-ms", "5001"},
        {"forza-telemetry", "--redline-percent", "101"},
        {"forza-telemetry", "--redline-release-percent", "101"},
        {"forza-telemetry", "--redline-percent", "80",
         "--redline-release-percent", "85"},
        {"forza-telemetry", "--redline-strength", "256"},
        {"forza-telemetry", "--redline-frequency", "256"},
        {"forza-telemetry", "--shift-ms", "9"},
        {"forza-telemetry", "--shift-ms", "501"},
        {"forza-telemetry", "--slip-threshold", "-0.1"},
        {"forza-telemetry", "--slip-threshold", "5.1"},
        {"forza-telemetry", "--slip-full", "-0.1"},
        {"forza-telemetry", "--slip-full", "5.1"},
        {"forza-telemetry", "--grip", "maybe"},
        {"forza-telemetry", "--grip-max", "256"},
        {"forza-telemetry", "--top-gear", "13"},
        {"forza-telemetry", "--top-gear", "-1"},
        {"forza-telemetry", "--top-gear", "abc"},
        {"forza-telemetry", "--session-token", "xyz"},
        {"forza-telemetry", "--session-token", "0123456789abcdef"},
        {"forza-telemetry", "--session-token",
         "0123456789abcdef0123456789ABCDEF", "--session-owner-pid", "0"},
        {"forza-telemetry", "--session-owner-pid", "1234"},
        {"forza-telemetry", "--unknown"},
        {"forza-telemetry", "--port"},
        {"forza-telemetry", "abc"},
        {"forza-telemetry", "1", "2"},
    };
    for (const auto& arguments : badCases) {
        ForzaTelemetryConfig config{};
        std::string error;
        const bool ok = parse(arguments, config, error);
        if (ok) {
            std::cerr << "Expected failure for:";
            for (const auto& argument : arguments) std::cerr << ' ' << argument;
            std::cerr << '\n';
        }
        assert(!ok);
        assert(!error.empty());
    }
}

void testBoundaryAcceptance() {
    ForzaTelemetryConfig config{};
    std::string error;
    assert((parse({"forza-telemetry", "--port", "1", "--seconds", "86400",
                  "--telemetry-timeout-ms", "50", "--redline-percent", "0",
                  "--redline-release-percent", "0", "--redline-strength", "0",
                  "--redline-frequency", "0", "--shift-ms", "10",
                  "--slip-threshold", "5", "--slip-full", "0",
                  "--grip", "on", "--grip-max", "255", "--top-gear", "12"},
                 config, error)));
    assert(config.port == 1);
    assert(config.seconds == 86400);
    assert(config.telemetryTimeoutMs == 50);
    assert(config.redlinePercent == 0);
    assert(config.redlineReleasePercent == 0);
    assert(config.redlineStrength == 0);
    assert(config.redlineFrequency == 0);
    assert(config.shiftMs == 10);
    assert(config.slipThreshold == 5.0);
    assert(config.slipFull == 0.0);
    assert(config.grip);
    assert(config.gripMax == 255);
    assert(config.topGear == 12);

    assert((parse({"forza-telemetry", "--port", "65535", "--seconds", "0",
                  "--telemetry-timeout-ms", "5000", "--redline-percent", "100",
                  "--redline-release-percent", "100", "--redline-strength", "255",
                  "--redline-frequency", "255", "--shift-ms", "500",
                  "--slip-threshold", "0", "--slip-full", "5",
                  "--grip", "off", "--grip-max", "0", "--top-gear", "0"},
                 config, error)));
    assert(config.port == 65535);
    assert(config.redlinePercent == 100);
    assert(config.redlineReleasePercent == 100);
    assert(config.redlineStrength == 255);
    assert(config.redlineFrequency == 255);
    assert(config.shiftMs == 500);
    assert(config.slipThreshold == 0.0);
    assert(config.slipFull == 5.0);
    assert(!config.grip);
    assert(config.gripMax == 0);
    assert(config.topGear == 0);
}

void testStartupAndSummaryOutput() {
    ForzaTelemetryConfig config{};
    std::string error;
    assert((parse({"forza-telemetry", "--port", "5400", "--redline-percent", "88",
                  "--redline-release-percent", "80", "--grip", "off",
                  "--top-gear", "7"},
                 config, error)));
    const auto startup = formatForzaTelemetryStartup(config);
    assert(startup.find("forza_telemetry_bind=127.0.0.1:5400") != std::string::npos);
    assert(startup.find("forza_telemetry_udp_port=5400") != std::string::npos);
    assert(startup.find("forza_telemetry_timeout_ms=500") != std::string::npos);
    assert(startup.find("forza_telemetry_redline_percent=88") != std::string::npos);
    assert(startup.find("forza_telemetry_redline_release_percent=80") != std::string::npos);
    assert(startup.find("forza_telemetry_redline_strength=120") != std::string::npos);
    assert(startup.find("forza_telemetry_redline_frequency=40") != std::string::npos);
    assert(startup.find("forza_telemetry_shift_ms=50") != std::string::npos);
    assert(startup.find("forza_telemetry_slip_threshold=0.5") != std::string::npos);
    assert(startup.find("forza_telemetry_slip_full=1.5") != std::string::npos);
    assert(startup.find("forza_telemetry_grip=off") != std::string::npos);
    assert(startup.find("forza_telemetry_grip_max=140") != std::string::npos);
    assert(startup.find("forza_telemetry_top_gear=7") != std::string::npos);

    ForzaTelemetryRuntimeStats stats{};
    stats.packets = 10;
    stats.validPackets = 8;
    stats.invalidPackets = 2;
    stats.triggerWrites = 5;
    stats.rumbleWrites = 3;
    const auto summary = formatForzaTelemetrySummary(config, stats);
    assert(summary.find("forza_telemetry_packets=10") != std::string::npos);
    assert(summary.find("forza_telemetry_valid_packets=8") != std::string::npos);
    assert(summary.find("forza_telemetry_invalid_packets=2") != std::string::npos);
    assert(summary.find("forza_telemetry_trigger_writes=5") != std::string::npos);
    assert(summary.find("forza_telemetry_rumble_writes=3") != std::string::npos);
    assert(summary.find("forza_telemetry_seconds=0") != std::string::npos);
}

} // namespace

int main() {
    testDefaultsAndUsage();
    testAllOptions();
    testInvalidArguments();
    testBoundaryAcceptance();
    testStartupAndSummaryOutput();
    std::cout << "forza telemetry output tests passed\n";
    return 0;
}
