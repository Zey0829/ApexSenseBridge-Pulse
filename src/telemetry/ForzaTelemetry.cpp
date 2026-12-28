#include "telemetry/ForzaTelemetry.h"

#include "platform/SessionControl.h"

#include <algorithm>
#include <bit>
#include <charconv>
#include <cmath>
#include <cstdlib>
#include <cstring>
#include <limits>
#include <sstream>
#include <string_view>

namespace asb::telemetry {
namespace {

constexpr std::size_t kOffsetIsRaceOn = 0;
constexpr std::size_t kOffsetEngineMaxRpm = 8;
constexpr std::size_t kOffsetEngineIdleRpm = 12;
constexpr std::size_t kOffsetCurrentEngineRpm = 16;
constexpr std::size_t kOffsetTireSlipRatio = 84;
constexpr std::size_t kOffsetDrivetrainType = 224;
constexpr std::size_t kBaseOffsetSpeed = 244;
constexpr std::size_t kBaseOffsetAccel = 303;
constexpr std::size_t kBaseOffsetBrake = 304;
constexpr std::size_t kBaseOffsetGear = 307;
constexpr std::size_t kBaseOffsetSteer = 308;

std::uint32_t readU32LE(const std::uint8_t* data) noexcept {
    return static_cast<std::uint32_t>(data[0]) |
           (static_cast<std::uint32_t>(data[1]) << 8) |
           (static_cast<std::uint32_t>(data[2]) << 16) |
           (static_cast<std::uint32_t>(data[3]) << 24);
}

float readFloatLE(const std::uint8_t* data) noexcept {
    return std::bit_cast<float>(readU32LE(data));
}

std::int32_t readInt32LE(const std::uint8_t* data) noexcept {
    return std::bit_cast<std::int32_t>(readU32LE(data));
}

bool parseUnsignedStrict(std::string_view text, unsigned long long& value) noexcept {
    if (text.empty()) return false;
    if (text.front() == '-' || text.front() == '+') return false;
    unsigned long long result = 0;
    const auto [ptr, ec] = std::from_chars(text.data(), text.data() + text.size(), result);
    if (ec != std::errc{} || ptr != text.data() + text.size()) return false;
    value = result;
    return true;
}

bool parseSignedStrict(std::string_view text, long long& value) noexcept {
    if (text.empty()) return false;
    long long result = 0;
    const auto [ptr, ec] = std::from_chars(text.data(), text.data() + text.size(), result);
    if (ec != std::errc{} || ptr != text.data() + text.size()) return false;
    value = result;
    return true;
}

bool parseDoubleStrict(std::string_view text, double& value) noexcept {
    if (text.empty()) return false;
    std::string copy(text);
    char* end = nullptr;
    const double result = std::strtod(copy.c_str(), &end);
    if (end != copy.c_str() + copy.size() || !std::isfinite(result)) return false;
    value = result;
    return true;
}

bool parseUIntRange(std::string_view text, unsigned long long minimum,
                    unsigned long long maximum, unsigned long long& value) noexcept {
    unsigned long long parsed = 0;
    if (!parseUnsignedStrict(text, parsed)) return false;
    if (parsed < minimum || parsed > maximum) return false;
    value = parsed;
    return true;
}

bool parseIntRange(std::string_view text, long long minimum, long long maximum,
                   long long& value) noexcept {
    long long parsed = 0;
    if (!parseSignedStrict(text, parsed)) return false;
    if (parsed < minimum || parsed > maximum) return false;
    value = parsed;
    return true;
}

bool parseDoubleRange(std::string_view text, double minimum, double maximum,
                      double& value) noexcept {
    double parsed = 0.0;
    if (!parseDoubleStrict(text, parsed)) return false;
    if (parsed < minimum || parsed > maximum) return false;
    value = parsed;
    return true;
}

} // namespace

std::optional<int> forzaDashShiftForLength(std::size_t length) noexcept {
    if (length == kForzaDashPacketLength311 || length == kForzaDashPacketLength331) {
        return 0;
    }
    if (length == kForzaDashPacketLength324) return 12;
    return std::nullopt;
}

std::optional<ForzaDashPacket> parseForzaDashPacket(
    std::span<const std::uint8_t> bytes) noexcept {
    const auto shift = forzaDashShiftForLength(bytes.size());
    if (!shift) return std::nullopt;
    const auto* data = bytes.data();
    ForzaDashPacket packet{};
    packet.length = bytes.size();
    packet.shift = *shift;
    packet.isRaceOn = readInt32LE(data + kOffsetIsRaceOn);
    packet.engineMaxRpm = readFloatLE(data + kOffsetEngineMaxRpm);
    packet.engineIdleRpm = readFloatLE(data + kOffsetEngineIdleRpm);
    packet.currentEngineRpm = readFloatLE(data + kOffsetCurrentEngineRpm);
    for (std::size_t wheel = 0; wheel < packet.tireSlipRatio.size(); ++wheel) {
        packet.tireSlipRatio[wheel] =
            readFloatLE(data + kOffsetTireSlipRatio + wheel * sizeof(float));
    }
    packet.drivetrainType = readInt32LE(data + kOffsetDrivetrainType);
    const auto tail = static_cast<std::size_t>(*shift);
    packet.speed = readFloatLE(data + kBaseOffsetSpeed + tail);
    packet.accel = data[kBaseOffsetAccel + tail];
    packet.brake = data[kBaseOffsetBrake + tail];
    packet.gear = data[kBaseOffsetGear + tail];
    packet.steer = std::bit_cast<std::int8_t>(data[kBaseOffsetSteer + tail]);
    return packet;
}

std::string forzaTelemetryUsage() {
    return
        "Usage: ApexSenseBridge forza-telemetry [index] [options]\n"
        "  --port <1..65535>                      UDP port on 127.0.0.1 (default 5301)\n"
        "  --seconds <0..86400>                   Run time; 0 runs until stop signal (default 0)\n"
        "  --telemetry-timeout-ms <50..5000>      No-packet reset timeout (default 500)\n"
        "  --redline-percent <0..100>             Redline engage ratio percent (default 92)\n"
        "  --redline-release-percent <0..100>     Redline release ratio percent, <= redline-percent (default 85)\n"
        "  --redline-strength <0..255>            Redline rattle strength (default 120)\n"
        "  --redline-frequency <0..255>           Redline rattle frequency (default 40)\n"
        "  --shift-ms <10..500>                   Shift click duration (default 50)\n"
        "  --slip-threshold <0..5>                Tire slip trigger threshold (default 0.5)\n"
        "  --slip-full <0..5>                     Tire slip full-scale value (default 1.5)\n"
        "  --grip on|off                          Grip vibration output (default on)\n"
        "  --grip-max <0..255>                    Grip vibration ceiling (default 140)\n"
        "  --top-gear <0..12>                     Suppress redline at or above this gear; 0 disables (default 0)\n"
        "  --session-token <32hex>                Optional BridgeSession IPC token\n"
        "  --session-owner-pid <pid>              Optional BridgeSession owner process id\n";
}

bool parseForzaTelemetryArguments(
    int argc, char** argv, ForzaTelemetryConfig& config, std::string& error) {
    config = ForzaTelemetryConfig{};
    error.clear();
    for (int index = 2; index < argc; ++index) {
        const std::string_view option = argv[index];
        const auto requireValue = [&](const char* name) -> const char* {
            if (index + 1 >= argc) {
                error = std::string(name) + " requires a value.";
                return nullptr;
            }
            return argv[++index];
        };

        if (option == "--port") {
            const char* value = requireValue("--port");
            if (!value) return false;
            unsigned long long parsed = 0;
            if (!parseUIntRange(value, 1, 65535, parsed)) {
                error = "--port requires an integer from 1 to 65535.";
                return false;
            }
            config.port = static_cast<std::uint16_t>(parsed);
        } else if (option == "--seconds") {
            const char* value = requireValue("--seconds");
            if (!value) return false;
            unsigned long long parsed = 0;
            if (!parseUIntRange(value, 0, 86400, parsed)) {
                error = "--seconds requires an integer from 0 to 86400.";
                return false;
            }
            config.seconds = static_cast<std::uint32_t>(parsed);
        } else if (option == "--telemetry-timeout-ms") {
            const char* value = requireValue("--telemetry-timeout-ms");
            if (!value) return false;
            long long parsed = 0;
            if (!parseIntRange(value, 50, 5000, parsed)) {
                error = "--telemetry-timeout-ms requires an integer from 50 to 5000.";
                return false;
            }
            config.telemetryTimeoutMs = static_cast<int>(parsed);
        } else if (option == "--redline-percent") {
            const char* value = requireValue("--redline-percent");
            if (!value) return false;
            long long parsed = 0;
            if (!parseIntRange(value, 0, 100, parsed)) {
                error = "--redline-percent requires an integer from 0 to 100.";
                return false;
            }
            config.redlinePercent = static_cast<int>(parsed);
        } else if (option == "--redline-release-percent") {
            const char* value = requireValue("--redline-release-percent");
            if (!value) return false;
            long long parsed = 0;
            if (!parseIntRange(value, 0, 100, parsed)) {
                error = "--redline-release-percent requires an integer from 0 to 100.";
                return false;
            }
            config.redlineReleasePercent = static_cast<int>(parsed);
        } else if (option == "--redline-strength") {
            const char* value = requireValue("--redline-strength");
            if (!value) return false;
            long long parsed = 0;
            if (!parseIntRange(value, 0, 255, parsed)) {
                error = "--redline-strength requires an integer from 0 to 255.";
                return false;
            }
            config.redlineStrength = static_cast<std::uint8_t>(parsed);
        } else if (option == "--redline-frequency") {
            const char* value = requireValue("--redline-frequency");
            if (!value) return false;
            long long parsed = 0;
            if (!parseIntRange(value, 0, 255, parsed)) {
                error = "--redline-frequency requires an integer from 0 to 255.";
                return false;
            }
            config.redlineFrequency = static_cast<std::uint8_t>(parsed);
        } else if (option == "--shift-ms") {
            const char* value = requireValue("--shift-ms");
            if (!value) return false;
            long long parsed = 0;
            if (!parseIntRange(value, 10, 500, parsed)) {
                error = "--shift-ms requires an integer from 10 to 500.";
                return false;
            }
            config.shiftMs = static_cast<int>(parsed);
        } else if (option == "--slip-threshold") {
            const char* value = requireValue("--slip-threshold");
            if (!value) return false;
            double parsed = 0.0;
            if (!parseDoubleRange(value, 0.0, 5.0, parsed)) {
                error = "--slip-threshold requires a number from 0 to 5.";
                return false;
            }
            config.slipThreshold = parsed;
        } else if (option == "--slip-full") {
            const char* value = requireValue("--slip-full");
            if (!value) return false;
            double parsed = 0.0;
            if (!parseDoubleRange(value, 0.0, 5.0, parsed)) {
                error = "--slip-full requires a number from 0 to 5.";
                return false;
            }
            config.slipFull = parsed;
        } else if (option == "--grip") {
            const char* value = requireValue("--grip");
            if (!value) return false;
            const std::string_view text(value);
            if (text == "on") {
                config.grip = true;
            } else if (text == "off") {
                config.grip = false;
            } else {
                error = "--grip requires on or off.";
                return false;
            }
        } else if (option == "--grip-max") {
            const char* value = requireValue("--grip-max");
            if (!value) return false;
            long long parsed = 0;
            if (!parseIntRange(value, 0, 255, parsed)) {
                error = "--grip-max requires an integer from 0 to 255.";
                return false;
            }
            config.gripMax = static_cast<std::uint8_t>(parsed);
        } else if (option == "--top-gear") {
            const char* value = requireValue("--top-gear");
            if (!value) return false;
            long long parsed = 0;
            if (!parseIntRange(value, 0, 12, parsed)) {
                error = "--top-gear requires an integer from 0 to 12.";
                return false;
            }
            config.topGear = static_cast<int>(parsed);
        } else if (option == "--session-token") {
            const char* value = requireValue("--session-token");
            if (!value) return false;
            if (!asb::platform::isValidSessionToken(value)) {
                error = "--session-token requires 32 hexadecimal characters.";
                return false;
            }
            config.sessionToken = value;
        } else if (option == "--session-owner-pid") {
            const char* value = requireValue("--session-owner-pid");
            if (!value) return false;
            unsigned long long parsed = 0;
            if (!parseUIntRange(value, 1,
                                (std::numeric_limits<std::uint32_t>::max)(), parsed)) {
                error = "--session-owner-pid requires a non-zero process ID.";
                return false;
            }
            config.sessionOwnerPid = static_cast<std::uint32_t>(parsed);
        } else if (!option.empty() && option.front() != '-') {
            if (config.deviceIndex) {
                error = "Unexpected positional argument: " + std::string(option);
                return false;
            }
            unsigned long long parsed = 0;
            if (!parseUnsignedStrict(option, parsed) ||
                parsed > (std::numeric_limits<std::size_t>::max)()) {
                error = "Invalid device index: " + std::string(option);
                return false;
            }
            config.deviceIndex = static_cast<std::size_t>(parsed);
        } else {
            error = "Unknown forza-telemetry option: " + std::string(option);
            return false;
        }
    }

    if (config.redlineReleasePercent > config.redlinePercent) {
        error = "--redline-release-percent must not exceed --redline-percent.";
        return false;
    }
    if (config.sessionOwnerPid && config.sessionToken.empty()) {
        error = "--session-owner-pid requires --session-token.";
        return false;
    }
    return true;
}

std::string formatForzaTelemetryStartup(const ForzaTelemetryConfig& config) {
    std::ostringstream out;
    out << "forza_telemetry_bind=127.0.0.1:" << config.port << '\n'
        << "forza_telemetry_udp_port=" << config.port << '\n'
        << "forza_telemetry_timeout_ms=" << config.telemetryTimeoutMs << '\n'
        << "forza_telemetry_redline_percent=" << config.redlinePercent << '\n'
        << "forza_telemetry_redline_release_percent=" << config.redlineReleasePercent << '\n'
        << "forza_telemetry_redline_strength="
        << static_cast<unsigned int>(config.redlineStrength) << '\n'
        << "forza_telemetry_redline_frequency="
        << static_cast<unsigned int>(config.redlineFrequency) << '\n'
        << "forza_telemetry_shift_ms=" << config.shiftMs << '\n'
        << "forza_telemetry_slip_threshold=" << config.slipThreshold << '\n'
        << "forza_telemetry_slip_full=" << config.slipFull << '\n'
        << "forza_telemetry_grip=" << (config.grip ? "on" : "off") << '\n'
        << "forza_telemetry_grip_max=" << static_cast<unsigned int>(config.gripMax)
        << '\n'
        << "forza_telemetry_top_gear=" << config.topGear << '\n';
    return out.str();
}

std::string formatForzaTelemetrySummary(
    const ForzaTelemetryConfig& config,
    const ForzaTelemetryRuntimeStats& stats) {
    std::ostringstream out;
    out << "forza_telemetry_packets=" << stats.packets << '\n'
        << "forza_telemetry_valid_packets=" << stats.validPackets << '\n'
        << "forza_telemetry_invalid_packets=" << stats.invalidPackets << '\n'
        << "forza_telemetry_trigger_writes=" << stats.triggerWrites << '\n'
        << "forza_telemetry_rumble_writes=" << stats.rumbleWrites << '\n'
        << "forza_telemetry_seconds=" << config.seconds << '\n';
    return out.str();
}

} // namespace asb::telemetry
