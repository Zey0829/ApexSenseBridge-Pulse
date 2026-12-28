#ifdef NDEBUG
#undef NDEBUG
#endif

#include "flydigi/Apex5Protocol.h"
#include "telemetry/ForzaTelemetryRules.h"

#include <array>
#include <cassert>
#include <cstdint>
#include <iostream>
#include <string>

namespace {

using asb::ForceTriggerCommand;
using asb::TriggerMode;
using asb::TriggerSide;
using asb::telemetry::ForzaDashPacket;
using asb::telemetry::ForzaRuleConfig;
using asb::telemetry::ForzaRuleOutput;
using asb::telemetry::ForzaTelemetryRules;

ForzaDashPacket makePacket() {
    ForzaDashPacket packet{};
    packet.length = 324;
    packet.shift = 12;
    packet.isRaceOn = 1;
    packet.engineMaxRpm = 8000.0f;
    packet.engineIdleRpm = 1000.0f;
    packet.currentEngineRpm = 0.0f;
    packet.tireSlipRatio = {0.0f, 0.0f, 0.0f, 0.0f};
    packet.drivetrainType = 0;
    packet.speed = 0.0f;
    packet.accel = 0;
    packet.brake = 0;
    packet.gear = 4;
    packet.steer = 0;
    return packet;
}

ForzaRuleOutput update(ForzaTelemetryRules& rules, const ForzaDashPacket& packet,
                       std::int64_t nowMs) {
    return rules.update(packet, nowMs);
}

ForceTriggerCommand normal(TriggerSide side) {
    ForceTriggerCommand command{};
    command.side = side;
    command.mode = TriggerMode::Normal;
    return command;
}

ForceTriggerCommand rattle(TriggerSide side, std::uint8_t amplitude,
                           std::uint8_t frequency) {
    ForceTriggerCommand command{};
    command.side = side;
    command.mode = TriggerMode::RecoilRattle;
    command.params = {0, 1, amplitude, frequency, 0};
    return command;
}

ForceTriggerCommand sniperBreak() {
    ForceTriggerCommand command{};
    command.side = TriggerSide::Right;
    command.mode = TriggerMode::SniperBreak;
    command.params = {40, 90, 130, 0, 0};
    return command;
}

void testNeutralPacketEmitsNothing() {
    ForzaTelemetryRules rules;
    const auto packet = makePacket();
    const auto output = rules.update(packet, 1000);
    assert(output.empty());
    assert(!rules.redlineActive());
}

void testBrakeSlipAmplitudeAndBytes() {
    {
        ForzaTelemetryRules rules;
        auto packet = makePacket();
        packet.brake = 26;
        packet.tireSlipRatio = {-1.0f, 0.0f, 0.0f, 0.0f};
        const auto output = rules.update(packet, 1000);
        assert(output.leftTrigger.has_value());
        assert(*output.leftTrigger == rattle(TriggerSide::Left, 110, 35));
        const auto report = asb::flydigi::buildForceTriggerRaw(*output.leftTrigger);
        std::array<std::uint8_t, 32> expected{};
        expected[0] = 0x03;
        expected[1] = 0x5A;
        expected[2] = 0xA5;
        expected[3] = 81; // 0x51 ForceTrigger command
        expected[4] = 10;
        expected[5] = 1; // apply
        expected[6] = 1; // Left
        expected[7] = 2; // RecoilRattle
        expected[8] = 0;
        expected[9] = 1;
        expected[10] = 110;
        expected[11] = 35;
        expected[12] = 0;
        assert(report == expected);
    }
    {
        ForzaTelemetryRules rules;
        auto packet = makePacket();
        packet.brake = 26;
        packet.tireSlipRatio = {-1.5f, 0.0f, 0.0f, 0.0f};
        const auto output = rules.update(packet, 1000);
        assert(output.leftTrigger.has_value());
        assert(*output.leftTrigger == rattle(TriggerSide::Left, 160, 35));
    }
    {
        ForzaTelemetryRules rules;
        auto packet = makePacket();
        packet.brake = 26;
        packet.tireSlipRatio = {-5.0f, 0.0f, 0.0f, 0.0f};
        const auto output = rules.update(packet, 1000);
        assert(output.leftTrigger.has_value());
        assert(*output.leftTrigger == rattle(TriggerSide::Left, 160, 35));
    }
    {
        // Brake must be strictly greater than 25 and slip strictly past threshold.
        ForzaTelemetryRules rules;
        auto packet = makePacket();
        packet.brake = 25;
        packet.tireSlipRatio = {-2.0f, 0.0f, 0.0f, 0.0f};
        assert(rules.update(packet, 1000).leftTrigger == std::nullopt);

        packet.brake = 26;
        packet.tireSlipRatio = {-0.5f, 0.0f, 0.0f, 0.0f};
        assert(rules.update(packet, 1010).leftTrigger == std::nullopt);

        packet.tireSlipRatio = {-0.6f, 0.0f, 0.0f, 0.0f};
        const auto output = rules.update(packet, 1020);
        assert(output.leftTrigger.has_value());
        assert(output.leftTrigger->mode == TriggerMode::RecoilRattle);
        assert(output.leftTrigger->params[2] == 70); // 60 + 10% of 100
    }
}

void testThrottleSlipAndPriority() {
    {
        ForzaTelemetryRules rules;
        auto packet = makePacket();
        packet.accel = 26;
        packet.tireSlipRatio = {1.5f, 0.0f, 0.0f, 0.0f};
        const auto output = rules.update(packet, 1000);
        assert(output.rightTrigger.has_value());
        assert(*output.rightTrigger == rattle(TriggerSide::Right, 160, 30));
    }
    {
        ForzaTelemetryRules rules;
        auto packet = makePacket();
        packet.accel = 25;
        packet.tireSlipRatio = {2.0f, 0.0f, 0.0f, 0.0f};
        assert(rules.update(packet, 1000).rightTrigger == std::nullopt);
    }
    {
        // Redline beats throttle slip.
        ForzaTelemetryRules rules;
        auto packet = makePacket();
        packet.gear = 5;
        packet.currentEngineRpm = 7500.0f; // 93.75%
        packet.accel = 26;
        packet.tireSlipRatio = {1.5f, 0.0f, 0.0f, 0.0f};
        const auto output = rules.update(packet, 1000);
        assert(output.rightTrigger.has_value());
        assert(*output.rightTrigger == rattle(TriggerSide::Right, 120, 40));
    }
    {
        // Shift click beats redline and throttle slip.
        ForzaTelemetryRules rules;
        auto packet = makePacket();
        packet.gear = 4;
        packet.currentEngineRpm = 7500.0f;
        packet.accel = 26;
        packet.tireSlipRatio = {1.5f, 0.0f, 0.0f, 0.0f};
        const auto first = rules.update(packet, 1000);
        assert(first.rightTrigger.has_value());
        assert(*first.rightTrigger == rattle(TriggerSide::Right, 120, 40));

        packet.gear = 5;
        const auto shifted = rules.update(packet, 1010);
        assert(shifted.rightTrigger.has_value());
        assert(*shifted.rightTrigger == sniperBreak());
        const auto report = asb::flydigi::buildForceTriggerRaw(*shifted.rightTrigger);
        std::array<std::uint8_t, 32> expected{};
        expected[0] = 0x03;
        expected[1] = 0x5A;
        expected[2] = 0xA5;
        expected[3] = 81; // 0x51
        expected[4] = 10;
        expected[5] = 1;
        expected[6] = 2; // Right
        expected[7] = 3; // SniperBreak
        expected[8] = 40;
        expected[9] = 90;
        expected[10] = 130;
        expected[11] = 0;
        expected[12] = 0;
        assert(report == expected);

        // Held for shift-ms (50 ms): active at +49, ended at +50.
        const auto held = rules.update(packet, 1059);
        assert(held.rightTrigger == std::nullopt);
        const auto ended = rules.update(packet, 1060);
        // The upshift latched redline suppression: the hint stays off at the
        // unchanged high RPM and throttle slip takes over.
        assert(!rules.redlineActive());
        assert(rules.redlineSuppressed());
        assert(ended.rightTrigger.has_value());
        assert(*ended.rightTrigger == rattle(TriggerSide::Right, 160, 30));
    }
    {
        // Shift suppresses throttle slip even when redline is off.
        ForzaTelemetryRules rules;
        auto packet = makePacket();
        packet.gear = 2;
        packet.currentEngineRpm = 2000.0f;
        packet.accel = 26;
        packet.tireSlipRatio = {1.5f, 0.0f, 0.0f, 0.0f};
        const auto first = rules.update(packet, 1000);
        assert(first.rightTrigger.has_value());
        assert(*first.rightTrigger == rattle(TriggerSide::Right, 160, 30));

        packet.gear = 3;
        const auto shifted = rules.update(packet, 1010);
        assert(shifted.rightTrigger.has_value());
        assert(*shifted.rightTrigger == sniperBreak());

        const auto ended = rules.update(packet, 1060);
        assert(ended.rightTrigger.has_value());
        assert(*ended.rightTrigger == rattle(TriggerSide::Right, 160, 30));
    }
}

void testRedlineHysteresisAndGearGating() {
    {
        ForzaTelemetryRules rules;
        auto packet = makePacket();
        packet.gear = 5;
        packet.currentEngineRpm = 7280.0f; // 91.0%
        assert(rules.update(packet, 1000).rightTrigger == std::nullopt);
        assert(!rules.redlineActive());

        packet.currentEngineRpm = 7360.0f; // 92.0% engages
        auto output = rules.update(packet, 1010);
        assert(output.rightTrigger.has_value());
        assert(*output.rightTrigger == rattle(TriggerSide::Right, 120, 40));
        assert(rules.redlineActive());

        packet.currentEngineRpm = 6880.0f; // 86.0% stays engaged
        assert(rules.update(packet, 1020).rightTrigger == std::nullopt);
        assert(rules.redlineActive());

        packet.currentEngineRpm = 6800.0f; // 85.0% is not below release
        assert(rules.update(packet, 1030).rightTrigger == std::nullopt);
        assert(rules.redlineActive());

        packet.currentEngineRpm = 6792.0f; // 84.9% releases
        output = rules.update(packet, 1040);
        assert(output.rightTrigger.has_value());
        assert(*output.rightTrigger == normal(TriggerSide::Right));
        assert(!rules.redlineActive());

        // Re-engage and drop to neutral: redline must not hint.
        packet.currentEngineRpm = 8000.0f;
        assert(rules.update(packet, 1050).rightTrigger.has_value());
        packet.gear = 0;
        output = rules.update(packet, 1060);
        assert(output.rightTrigger.has_value());
        assert(*output.rightTrigger == normal(TriggerSide::Right));
        assert(!rules.redlineActive());

        // Reverse gear (outside 1..10) also suppresses.
        packet.gear = 11;
        assert(rules.update(packet, 1070).rightTrigger == std::nullopt);
        assert(!rules.redlineActive());
    }
    {
        // Top gear suppression: gear >= topGear never hints.
        ForzaRuleConfig config{};
        config.topGear = 6;
        ForzaTelemetryRules rules(config);
        auto packet = makePacket();
        packet.gear = 5;
        packet.currentEngineRpm = 8000.0f;
        const auto allowed = rules.update(packet, 1000);
        assert(allowed.rightTrigger.has_value());
        assert(*allowed.rightTrigger == rattle(TriggerSide::Right, 120, 40));

        packet.gear = 6;
        // Gear 5 -> 6 also starts a 50 ms shift click; wait for it to end.
        const auto shifted = rules.update(packet, 1100);
        assert(shifted.rightTrigger == sniperBreak());
        const auto suppressed = rules.update(packet, 1150);
        assert(suppressed.rightTrigger.has_value());
        assert(*suppressed.rightTrigger == normal(TriggerSide::Right));
        assert(!rules.redlineActive());
    }
    {
        // topGear 0 disables suppression.
        ForzaRuleConfig config{};
        config.topGear = 0;
        ForzaTelemetryRules rules(config);
        auto packet = makePacket();
        packet.gear = 10;
        packet.currentEngineRpm = 8000.0f;
        const auto output = rules.update(packet, 1000);
        assert(output.rightTrigger.has_value());
        assert(*output.rightTrigger == rattle(TriggerSide::Right, 120, 40));
    }
    {
        // Custom redline strength/frequency.
        ForzaRuleConfig config{};
        config.redlinePercent = 90;
        config.redlineReleasePercent = 80;
        config.redlineStrength = 77;
        config.redlineFrequency = 33;
        ForzaTelemetryRules rules(config);
        auto packet = makePacket();
        packet.gear = 3;
        packet.currentEngineRpm = 7200.0f; // 90%
        const auto output = rules.update(packet, 1000);
        assert(output.rightTrigger.has_value());
        assert(*output.rightTrigger == rattle(TriggerSide::Right, 77, 33));
    }
}

void testRedlineSuppressionAfterGearChange() {
    {
        // An upshift while still at redline suppresses the redline hint until
        // RPM falls below the release threshold.
        ForzaTelemetryRules rules;
        auto packet = makePacket();
        packet.gear = 5;
        packet.currentEngineRpm = 7600.0f; // 95%
        const auto active = rules.update(packet, 1000);
        assert(active.rightTrigger.has_value());
        assert(*active.rightTrigger == rattle(TriggerSide::Right, 120, 40));
        assert(rules.redlineActive());

        packet.gear = 6;
        const auto shifted = rules.update(packet, 1010);
        assert(shifted.rightTrigger.has_value());
        assert(*shifted.rightTrigger == sniperBreak());
        assert(!rules.redlineActive());
        assert(rules.redlineSuppressed());

        // Shift click ended; RPM unchanged: redline must stay off (the
        // right trigger returns to Normal instead of re-engaging).
        const auto afterShift = rules.update(packet, 1060);
        assert(afterShift.rightTrigger.has_value());
        assert(*afterShift.rightTrigger == normal(TriggerSide::Right));
        assert(!rules.redlineActive());
        assert(rules.redlineSuppressed());

        // Between release and engage: still suppressed.
        packet.currentEngineRpm = 6880.0f; // 86%
        assert(rules.update(packet, 1070).rightTrigger == std::nullopt);
        assert(!rules.redlineActive());
        assert(rules.redlineSuppressed());

        // Back at/above engage while suppressed: must not re-show redline.
        packet.currentEngineRpm = 7600.0f;
        assert(rules.update(packet, 1080).rightTrigger == std::nullopt);
        assert(!rules.redlineActive());
        assert(rules.redlineSuppressed());

        // Falling below release clears the latch; redline stays off.
        packet.currentEngineRpm = 6792.0f; // 84.9%
        assert(rules.update(packet, 1090).rightTrigger == std::nullopt);
        assert(!rules.redlineActive());
        assert(!rules.redlineSuppressed());

        // Rising above the engage threshold shows redline again.
        packet.currentEngineRpm = 7440.0f; // 93%
        const auto reengaged = rules.update(packet, 1100);
        assert(reengaged.rightTrigger.has_value());
        assert(*reengaged.rightTrigger == rattle(TriggerSide::Right, 120, 40));
        assert(rules.redlineActive());
    }
    {
        // Neutral and reverse clear the suppression latch and redline.
        ForzaTelemetryRules rules;
        auto packet = makePacket();
        packet.gear = 4;
        packet.currentEngineRpm = 7600.0f;
        assert(rules.update(packet, 1000).rightTrigger.has_value());
        packet.gear = 5;
        const auto shifted = rules.update(packet, 1010);
        assert(shifted.rightTrigger.has_value());
        assert(*shifted.rightTrigger == sniperBreak());
        assert(rules.redlineSuppressed());

        packet.gear = 0; // neutral
        assert(rules.update(packet, 1020).rightTrigger == std::nullopt);
        assert(!rules.redlineSuppressed());
        assert(!rules.redlineActive());

        // Wait out the prior shift click window, then re-enter a forward gear
        // at high RPM: redline is eligible again.
        packet.gear = 5;
        const auto afterNeutral = rules.update(packet, 1070);
        assert(afterNeutral.rightTrigger.has_value());
        assert(*afterNeutral.rightTrigger == rattle(TriggerSide::Right, 120, 40));
        assert(rules.redlineActive());

        // Build suppression again with another forward shift, then reverse.
        packet.gear = 6;
        const auto shiftedAgain = rules.update(packet, 1080);
        assert(shiftedAgain.rightTrigger.has_value());
        assert(*shiftedAgain.rightTrigger == sniperBreak());
        assert(rules.redlineSuppressed());
        packet.gear = 11; // reverse (outside 1..10)
        assert(rules.update(packet, 1090).rightTrigger == std::nullopt);
        assert(!rules.redlineSuppressed());
        assert(!rules.redlineActive());

        packet.gear = 6;
        const auto afterReverse = rules.update(packet, 1140);
        assert(afterReverse.rightTrigger.has_value());
        assert(*afterReverse.rightTrigger == rattle(TriggerSide::Right, 120, 40));
        assert(rules.redlineActive());
    }
    {
        // reset() clears the suppression latch.
        ForzaTelemetryRules rules;
        auto packet = makePacket();
        packet.gear = 4;
        packet.currentEngineRpm = 7600.0f;
        assert(rules.update(packet, 1000).rightTrigger.has_value());
        packet.gear = 5;
        const auto shifted = rules.update(packet, 1010);
        assert(shifted.rightTrigger.has_value());
        assert(*shifted.rightTrigger == sniperBreak());
        assert(rules.redlineSuppressed());

        const auto reset = rules.reset();
        assert(reset.rightTrigger == normal(TriggerSide::Right));
        assert(!rules.redlineSuppressed());
        assert(!rules.redlineActive());

        const auto resumed = rules.update(packet, 1020);
        assert(resumed.rightTrigger.has_value());
        assert(*resumed.rightTrigger == rattle(TriggerSide::Right, 120, 40));
        assert(rules.redlineActive());
    }
}

void testRaceOnZeroAndTimeoutReset() {
    ForzaTelemetryRules rules;
    auto packet = makePacket();
    packet.currentEngineRpm = 8000.0f;
    packet.accel = 26;
    packet.brake = 26;
    packet.tireSlipRatio = {-1.5f, 1.5f, 0.0f, 0.0f};
    const auto active = rules.update(packet, 1000);
    assert(active.leftTrigger.has_value());
    assert(active.rightTrigger.has_value());
    assert(active.rumble.has_value());

    auto raceOff = packet;
    raceOff.isRaceOn = 0;
    const auto resetOutput = rules.update(raceOff, 1010);
    assert(resetOutput.leftTrigger == normal(TriggerSide::Left));
    assert(resetOutput.rightTrigger == normal(TriggerSide::Right));
    assert((resetOutput.rumble == std::pair<std::uint8_t, std::uint8_t>{0, 0}));
    assert(rules.update(raceOff, 1020).empty());

    // Reactivate, then let the timeout expire.
    const auto reactivated = rules.update(packet, 1030);
    assert(reactivated.leftTrigger.has_value());
    assert(rules.poll(1529).empty()); // 499 ms since last valid packet
    const auto timedOut = rules.poll(1530); // 500 ms
    assert(timedOut.leftTrigger == normal(TriggerSide::Left));
    assert(timedOut.rightTrigger == normal(TriggerSide::Right));
    assert((timedOut.rumble == std::pair<std::uint8_t, std::uint8_t>{0, 0}));
    assert(rules.poll(1600).empty());
}

void testTimeoutConfigurable() {
    ForzaRuleConfig config{};
    config.telemetryTimeoutMs = 250;
    ForzaTelemetryRules rules(config);
    auto packet = makePacket();
    packet.accel = 26;
    packet.tireSlipRatio = {1.5f, 0.0f, 0.0f, 0.0f};
    assert(rules.update(packet, 500).rightTrigger.has_value());
    assert(rules.poll(749).empty());
    const auto timeout = rules.poll(750);
    assert(timeout.rightTrigger == normal(TriggerSide::Right));
}

void testGripBaseAndSlipOverlay() {
    {
        ForzaTelemetryRules rules;
        auto packet = makePacket();
        packet.currentEngineRpm = 4000.0f; // ratio 0.5 -> base 70
        const auto output = rules.update(packet, 1000);
        assert((output.rumble == std::pair<std::uint8_t, std::uint8_t>{70, 70}));
    }
    {
        // Change of exactly 1 is skipped; change of 2 is queued.
        ForzaTelemetryRules rules;
        auto packet = makePacket();
        packet.currentEngineRpm = 4000.0f; // 70
        assert(rules.update(packet, 1000).rumble.has_value());
        packet.currentEngineRpm = 4057.0f; // round(70.9975) = 71, delta 1
        assert(rules.update(packet, 1010).rumble == std::nullopt);
        packet.currentEngineRpm = 4114.0f; // round(71.995) = 72, delta 2
        const auto output = rules.update(packet, 1020);
        assert((output.rumble == std::pair<std::uint8_t, std::uint8_t>{72, 72}));
    }
    {
        // FWD: front wheels FL/FR feed left/right grip.
        ForzaTelemetryRules rules;
        auto packet = makePacket();
        packet.drivetrainType = 0;
        packet.currentEngineRpm = 4000.0f;
        packet.tireSlipRatio = {1.5f, 0.0f, 0.0f, 1.5f};
        const auto output = rules.update(packet, 1000);
        assert((output.rumble == std::pair<std::uint8_t, std::uint8_t>{140, 70}));
    }
    {
        // RWD: rear wheels RL/RR feed left/right grip.
        ForzaTelemetryRules rules;
        auto packet = makePacket();
        packet.drivetrainType = 1;
        packet.currentEngineRpm = 4000.0f;
        packet.tireSlipRatio = {1.5f, 0.0f, 0.0f, 1.5f};
        const auto output = rules.update(packet, 1000);
        assert((output.rumble == std::pair<std::uint8_t, std::uint8_t>{70, 140}));
    }
    {
        // AWD: all four wheels, max per side, clamped to gripMax.
        ForzaRuleConfig config{};
        config.gripMax = 200;
        ForzaTelemetryRules rules(config);
        auto packet = makePacket();
        packet.drivetrainType = 2;
        packet.currentEngineRpm = 2000.0f; // ratio 0.25 -> base 50
        packet.tireSlipRatio = {0.75f, 0.75f, 1.5f, 0.0f};
        const auto output = rules.update(packet, 1000);
        // left max(0.75,1.5)=1.5 -> +200 clamp 200; right max(0.75,0)=0.75 -> +100 = 150
        assert((output.rumble == std::pair<std::uint8_t, std::uint8_t>{200, 150}));
    }
    {
        // Grip off always outputs 0 (and emits nothing from the neutral baseline).
        ForzaRuleConfig config{};
        config.grip = false;
        ForzaTelemetryRules rules(config);
        auto packet = makePacket();
        packet.currentEngineRpm = 8000.0f;
        packet.tireSlipRatio = {1.5f, 1.5f, 1.5f, 1.5f};
        assert(rules.update(packet, 1000).rumble == std::nullopt);
    }
}

void testResetClearsShiftAndRedlineState() {
    ForzaTelemetryRules rules;
    auto packet = makePacket();
    packet.gear = 4;
    packet.currentEngineRpm = 7500.0f;
    const auto first = rules.update(packet, 1000);
    assert(first.rightTrigger.has_value());

    packet.gear = 5;
    const auto shifted = rules.update(packet, 1010);
    assert(shifted.rightTrigger.has_value());
    assert(*shifted.rightTrigger == sniperBreak());

    const auto reset = rules.reset();
    assert(reset.leftTrigger == std::nullopt);
    assert(reset.rightTrigger == normal(TriggerSide::Right));
    assert(reset.rumble.has_value());
    assert(!rules.redlineActive());
    assert(!rules.shiftActive(1010));

    // After reset the first packet must not fabricate a shift click.
    packet.gear = 5;
    packet.currentEngineRpm = 4000.0f;
    packet.accel = 26;
    packet.tireSlipRatio = {1.5f, 0.0f, 0.0f, 0.0f};
    const auto afterReset = rules.update(packet, 1020);
    assert(afterReset.rightTrigger.has_value());
    assert(*afterReset.rightTrigger == rattle(TriggerSide::Right, 160, 30));
}

void testStateChangeOnlyAndParameterDedup() {
    ForzaTelemetryRules rules;
    auto packet = makePacket();
    packet.accel = 26;
    packet.tireSlipRatio = {1.0f, 0.0f, 0.0f, 0.0f};
    const auto first = rules.update(packet, 1000);
    assert(first.rightTrigger.has_value());
    assert(*first.rightTrigger == rattle(TriggerSide::Right, 110, 30));

    assert(rules.update(packet, 1010).rightTrigger == std::nullopt);

    packet.tireSlipRatio = {1.1f, 0.0f, 0.0f, 0.0f};
    const auto changed = rules.update(packet, 1020);
    assert(changed.rightTrigger.has_value());
    assert(*changed.rightTrigger == rattle(TriggerSide::Right, 120, 30));
}

} // namespace

int main() {
    testNeutralPacketEmitsNothing();
    testBrakeSlipAmplitudeAndBytes();
    testThrottleSlipAndPriority();
    testRedlineHysteresisAndGearGating();
    testRedlineSuppressionAfterGearChange();
    testRaceOnZeroAndTimeoutReset();
    testTimeoutConfigurable();
    testGripBaseAndSlipOverlay();
    testResetClearsShiftAndRedlineState();
    testStateChangeOnlyAndParameterDedup();
    std::cout << "forza rules tests passed\n";
    return 0;
}
