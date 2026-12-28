#pragma once

#include <array>
#include <cstddef>
#include <cstdint>
#include <optional>
#include <span>
#include <string>

namespace asb::telemetry {

// Forza "Dash" UDP telemetry packets supported by the engine:
// 311 and 331 byte variants use offset 0; the 324 byte variant carries a
// 12 byte shift for the tail fields (speed/accel/brake/gear/steer).
inline constexpr std::size_t kForzaDashPacketLength311 = 311;
inline constexpr std::size_t kForzaDashPacketLength324 = 324;
inline constexpr std::size_t kForzaDashPacketLength331 = 331;

struct ForzaDashPacket {
    std::size_t length = 0;
    int shift = 0;
    std::int32_t isRaceOn = 0;
    float engineMaxRpm = 0.0f;
    float engineIdleRpm = 0.0f;
    float currentEngineRpm = 0.0f;
    std::array<float, 4> tireSlipRatio{};
    std::int32_t drivetrainType = 0;
    float speed = 0.0f;
    std::uint8_t accel = 0;
    std::uint8_t brake = 0;
    std::uint8_t gear = 0;
    std::int8_t steer = 0;
};

// Returns the tail-field byte shift (12 for 324, 0 for 311/331) or nullopt
// for unsupported datagram sizes.
[[nodiscard]] std::optional<int> forzaDashShiftForLength(std::size_t length) noexcept;

[[nodiscard]] std::optional<ForzaDashPacket> parseForzaDashPacket(
    std::span<const std::uint8_t> bytes) noexcept;

struct ForzaTelemetryConfig {
    std::optional<std::size_t> deviceIndex;
    std::uint16_t port = 5301;
    std::uint32_t seconds = 0;
    int telemetryTimeoutMs = 500;
    int redlinePercent = 92;
    int redlineReleasePercent = 85;
    std::uint8_t redlineStrength = 120;
    std::uint8_t redlineFrequency = 40;
    int shiftMs = 50;
    double slipThreshold = 0.5;
    double slipFull = 1.5;
    bool grip = true;
    std::uint8_t gripMax = 140;
    int topGear = 0;
    std::string sessionToken;
    std::optional<std::uint32_t> sessionOwnerPid;
};

struct ForzaTelemetryRuntimeStats {
    std::uint64_t packets = 0;
    std::uint64_t validPackets = 0;
    std::uint64_t invalidPackets = 0;
    std::uint64_t triggerWrites = 0;
    std::uint64_t rumbleWrites = 0;
};

[[nodiscard]] bool parseForzaTelemetryArguments(
    int argc, char** argv, ForzaTelemetryConfig& config, std::string& error);

[[nodiscard]] std::string forzaTelemetryUsage();

[[nodiscard]] std::string formatForzaTelemetryStartup(
    const ForzaTelemetryConfig& config);

[[nodiscard]] std::string formatForzaTelemetrySummary(
    const ForzaTelemetryConfig& config,
    const ForzaTelemetryRuntimeStats& stats);

} // namespace asb::telemetry
