#pragma once

#include "core/TriggerEffect.h"
#include "telemetry/ForzaTelemetry.h"

#include <cstdint>
#include <optional>
#include <utility>

namespace asb::telemetry {

struct ForzaRuleConfig {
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
};

// Only fields that changed since the previous queued write are populated.
struct ForzaRuleOutput {
    std::optional<asb::ForceTriggerCommand> leftTrigger;
    std::optional<asb::ForceTriggerCommand> rightTrigger;
    std::optional<std::pair<std::uint8_t, std::uint8_t>> rumble;

    [[nodiscard]] bool empty() const noexcept {
        return !leftTrigger && !rightTrigger && !rumble;
    }
};

class ForzaTelemetryRules {
public:
    explicit ForzaTelemetryRules(ForzaRuleConfig config = {});

    // Applies one parsed Dash packet at monotonic time nowMs.
    [[nodiscard]] ForzaRuleOutput update(const ForzaDashPacket& packet,
                                         std::int64_t nowMs);

    // Applies the no-valid-packet timeout and resets when the state is stale.
    [[nodiscard]] ForzaRuleOutput poll(std::int64_t nowMs);

    // Immediately resets to neutral (both triggers Normal, grip 0).
    [[nodiscard]] ForzaRuleOutput reset();

    [[nodiscard]] const ForzaRuleConfig& config() const noexcept { return config_; }
    [[nodiscard]] bool redlineActive() const noexcept { return redlineActive_; }
    [[nodiscard]] bool redlineSuppressed() const noexcept {
        return redlineSuppressed_;
    }
    [[nodiscard]] bool shiftActive(std::int64_t nowMs) const noexcept {
        return shiftUntilMs_ && nowMs < *shiftUntilMs_;
    }

private:
    [[nodiscard]] std::uint8_t slipAmplitude(double slipMagnitude) const noexcept;
    [[nodiscard]] double normalizedSlip(double slipMagnitude) const noexcept;

    ForzaRuleConfig config_{};
    std::optional<std::uint8_t> previousGear_;
    bool redlineActive_ = false;
    bool redlineSuppressed_ = false;
    std::optional<std::int64_t> shiftUntilMs_;
    std::optional<std::int64_t> lastValidPacketMs_;
    asb::ForceTriggerCommand lastLeftCommand_{};
    asb::ForceTriggerCommand lastRightCommand_{};
    std::uint8_t lastGripLeft_ = 0;
    std::uint8_t lastGripRight_ = 0;
};

} // namespace asb::telemetry
