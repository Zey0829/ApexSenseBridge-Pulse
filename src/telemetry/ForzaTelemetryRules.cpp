#include "telemetry/ForzaTelemetryRules.h"

#include <algorithm>
#include <array>
#include <cmath>

namespace asb::telemetry {
namespace {

constexpr std::uint8_t kBrakeSlipFrequency = 35;
constexpr std::uint8_t kThrottleSlipFrequency = 30;
constexpr double kSlipMinimumAmplitude = 60.0;
constexpr double kSlipMaximumAmplitude = 160.0;

asb::ForceTriggerCommand makeCommand(asb::TriggerSide side,
                                     asb::TriggerMode mode,
                                     std::array<std::uint8_t, 5> params) {
    asb::ForceTriggerCommand command{};
    command.side = side;
    command.mode = mode;
    command.params = params;
    return command;
}

asb::ForceTriggerCommand makeNormal(asb::TriggerSide side) {
    return makeCommand(side, asb::TriggerMode::Normal, {0, 0, 0, 0, 0});
}

asb::ForceTriggerCommand makeRecoilRattle(asb::TriggerSide side,
                                          std::uint8_t amplitude,
                                          std::uint8_t frequency) {
    return makeCommand(side, asb::TriggerMode::RecoilRattle,
                       {0, 1, amplitude, frequency, 0});
}

asb::ForceTriggerCommand makeShiftBreak() {
    return makeCommand(asb::TriggerSide::Right, asb::TriggerMode::SniperBreak,
                       {40, 90, 130, 0, 0});
}

bool isForwardGear(std::uint8_t gear) noexcept {
    return gear >= 1 && gear <= 10;
}

} // namespace

ForzaTelemetryRules::ForzaTelemetryRules(ForzaRuleConfig config)
    : config_(config),
      lastLeftCommand_(makeNormal(asb::TriggerSide::Left)),
      lastRightCommand_(makeNormal(asb::TriggerSide::Right)) {}

std::uint8_t ForzaTelemetryRules::slipAmplitude(double slipMagnitude) const noexcept {
    const double threshold = std::max(config_.slipThreshold, 0.0);
    const double full = std::max(config_.slipFull, 0.0);
    double fraction = 0.0;
    if (full > threshold) {
        fraction = (slipMagnitude - threshold) / (full - threshold);
    } else {
        fraction = slipMagnitude > threshold ? 1.0 : 0.0;
    }
    fraction = std::clamp(fraction, 0.0, 1.0);
    const double amplitude = kSlipMinimumAmplitude +
                             fraction * (kSlipMaximumAmplitude - kSlipMinimumAmplitude);
    return static_cast<std::uint8_t>(std::lround(
        std::clamp(amplitude, kSlipMinimumAmplitude, kSlipMaximumAmplitude)));
}

double ForzaTelemetryRules::normalizedSlip(double slipMagnitude) const noexcept {
    const double full = config_.slipFull;
    if (full <= 0.0) return slipMagnitude > 0.0 ? 1.0 : 0.0;
    return std::clamp(slipMagnitude / full, 0.0, 1.0);
}

ForzaRuleOutput ForzaTelemetryRules::reset() {
    previousGear_.reset();
    redlineActive_ = false;
    redlineSuppressed_ = false;
    shiftUntilMs_.reset();
    lastValidPacketMs_.reset();

    ForzaRuleOutput output{};
    const auto normalLeft = makeNormal(asb::TriggerSide::Left);
    const auto normalRight = makeNormal(asb::TriggerSide::Right);
    if (!(lastLeftCommand_ == normalLeft)) {
        output.leftTrigger = normalLeft;
        lastLeftCommand_ = normalLeft;
    }
    if (!(lastRightCommand_ == normalRight)) {
        output.rightTrigger = normalRight;
        lastRightCommand_ = normalRight;
    }
    if (lastGripLeft_ != 0 || lastGripRight_ != 0) {
        output.rumble = std::make_pair(std::uint8_t{0}, std::uint8_t{0});
        lastGripLeft_ = 0;
        lastGripRight_ = 0;
    }
    return output;
}

ForzaRuleOutput ForzaTelemetryRules::poll(std::int64_t nowMs) {
    if (!lastValidPacketMs_) return {};
    if (nowMs - *lastValidPacketMs_ < config_.telemetryTimeoutMs) return {};
    return reset();
}

ForzaRuleOutput ForzaTelemetryRules::update(const ForzaDashPacket& packet,
                                            std::int64_t nowMs) {
    if (packet.isRaceOn == 0) {
        auto output = reset();
        lastValidPacketMs_ = nowMs;
        return output;
    }
    lastValidPacketMs_ = nowMs;

    ForzaRuleOutput output{};

    // Shift click: previous and current gear must both be forward gears 1..10.
    if (previousGear_ && isForwardGear(*previousGear_) &&
        isForwardGear(packet.gear) && *previousGear_ != packet.gear) {
        shiftUntilMs_ = nowMs + config_.shiftMs;
        // A shift with the engine still at/above redline must not re-show the
        // redline hint once the shift click ends.
        redlineSuppressed_ = true;
    }
    previousGear_ = packet.gear;

    // Engine speed ratio (0..1).
    double rpmRatio = 0.0;
    if (std::isfinite(packet.engineMaxRpm) && packet.engineMaxRpm > 0.0f &&
        std::isfinite(packet.currentEngineRpm)) {
        rpmRatio = std::clamp(
            static_cast<double>(packet.currentEngineRpm) /
                static_cast<double>(packet.engineMaxRpm),
            0.0, 1.0);
    }
    const double rpmPercent = rpmRatio * 100.0;

    // Redline latch with engage/release hysteresis and gear gating.
    const bool forwardGear = isForwardGear(packet.gear);
    const bool topGearSuppressed =
        config_.topGear > 0 && static_cast<int>(packet.gear) >= config_.topGear;
    const bool redlineEligible = forwardGear && !topGearSuppressed;
    if (!redlineEligible) {
        redlineSuppressed_ = false;
        redlineActive_ = false;
    } else if (redlineSuppressed_) {
        redlineActive_ = false;
        if (rpmPercent < static_cast<double>(config_.redlineReleasePercent)) {
            redlineSuppressed_ = false;
        }
    } else if (rpmPercent >= static_cast<double>(config_.redlinePercent)) {
        redlineActive_ = true;
    } else if (rpmPercent < static_cast<double>(config_.redlineReleasePercent)) {
        redlineActive_ = false;
    }

    std::array<double, 4> slips{};
    for (std::size_t wheel = 0; wheel < slips.size(); ++wheel) {
        const float value = packet.tireSlipRatio[wheel];
        slips[wheel] = std::isfinite(value) ? static_cast<double>(value) : 0.0;
    }
    const double minSlip = *std::min_element(slips.begin(), slips.end());
    const double maxSlip = *std::max_element(slips.begin(), slips.end());

    // Left trigger: brake slip rattle only.
    auto leftCommand = makeNormal(asb::TriggerSide::Left);
    if (static_cast<int>(packet.brake) > 25 &&
        minSlip < -config_.slipThreshold) {
        leftCommand = makeRecoilRattle(asb::TriggerSide::Left,
                                       slipAmplitude(-minSlip),
                                       kBrakeSlipFrequency);
    }
    if (!(leftCommand == lastLeftCommand_)) {
        output.leftTrigger = leftCommand;
        lastLeftCommand_ = leftCommand;
    }

    // Right trigger priority: shift > redline > throttle slip > Normal.
    const bool shiftActiveNow = shiftActive(nowMs);
    asb::ForceTriggerCommand rightCommand = makeNormal(asb::TriggerSide::Right);
    if (shiftActiveNow) {
        rightCommand = makeShiftBreak();
    } else if (redlineActive_) {
        rightCommand = makeRecoilRattle(asb::TriggerSide::Right,
                                        config_.redlineStrength,
                                        config_.redlineFrequency);
    } else if (static_cast<int>(packet.accel) > 25 &&
               maxSlip > config_.slipThreshold) {
        rightCommand = makeRecoilRattle(asb::TriggerSide::Right,
                                        slipAmplitude(maxSlip),
                                        kThrottleSlipFrequency);
    }
    if (!(rightCommand == lastRightCommand_)) {
        output.rightTrigger = rightCommand;
        lastRightCommand_ = rightCommand;
    }

    // Grip vibration: engine-speed base plus drivetrain wheel slip overlay.
    std::uint8_t targetLeft = 0;
    std::uint8_t targetRight = 0;
    if (config_.grip) {
        const int base = static_cast<int>(
            std::lround(rpmRatio * static_cast<double>(config_.gripMax)));
        double leftSlip = 0.0;
        double rightSlip = 0.0;
        switch (packet.drivetrainType) {
        case 0: // FWD: front wheels FL/FR
            leftSlip = std::abs(slips[0]);
            rightSlip = std::abs(slips[1]);
            break;
        case 1: // RWD: rear wheels RL/RR
            leftSlip = std::abs(slips[2]);
            rightSlip = std::abs(slips[3]);
            break;
        case 2: // AWD: all four wheels
            leftSlip = std::max(std::abs(slips[0]), std::abs(slips[2]));
            rightSlip = std::max(std::abs(slips[1]), std::abs(slips[3]));
            break;
        default:
            break;
        }
        const double gripMax = static_cast<double>(config_.gripMax);
        const int leftValue = base + static_cast<int>(
            std::lround(normalizedSlip(leftSlip) * gripMax));
        const int rightValue = base + static_cast<int>(
            std::lround(normalizedSlip(rightSlip) * gripMax));
        targetLeft = static_cast<std::uint8_t>(
            std::clamp(leftValue, 0, static_cast<int>(config_.gripMax)));
        targetRight = static_cast<std::uint8_t>(
            std::clamp(rightValue, 0, static_cast<int>(config_.gripMax)));
    }
    const int leftDelta = std::abs(static_cast<int>(targetLeft) -
                                   static_cast<int>(lastGripLeft_));
    const int rightDelta = std::abs(static_cast<int>(targetRight) -
                                    static_cast<int>(lastGripRight_));
    if (leftDelta >= 2 || rightDelta >= 2) {
        output.rumble = std::pair<std::uint8_t, std::uint8_t>{targetLeft, targetRight};
        lastGripLeft_ = targetLeft;
        lastGripRight_ = targetRight;
    }

    return output;
}

} // namespace asb::telemetry
