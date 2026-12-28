#ifdef NDEBUG
#undef NDEBUG
#endif

#include "telemetry/ForzaTelemetry.h"

#include <array>
#include <bit>
#include <cassert>
#include <cmath>
#include <cstddef>
#include <cstdint>
#include <cstring>
#include <iostream>
#include <optional>
#include <vector>

namespace {

using asb::telemetry::ForzaDashPacket;
using asb::telemetry::forzaDashShiftForLength;
using asb::telemetry::parseForzaDashPacket;

void writeU32LE(std::vector<std::uint8_t>& bytes, std::size_t offset,
                std::uint32_t value) {
    bytes[offset] = static_cast<std::uint8_t>(value & 0xFF);
    bytes[offset + 1] = static_cast<std::uint8_t>((value >> 8) & 0xFF);
    bytes[offset + 2] = static_cast<std::uint8_t>((value >> 16) & 0xFF);
    bytes[offset + 3] = static_cast<std::uint8_t>((value >> 24) & 0xFF);
}

void writeFloatLE(std::vector<std::uint8_t>& bytes, std::size_t offset,
                  float value) {
    writeU32LE(bytes, offset, std::bit_cast<std::uint32_t>(value));
}

void writeInt32LE(std::vector<std::uint8_t>& bytes, std::size_t offset,
                  std::int32_t value) {
    writeU32LE(bytes, offset, std::bit_cast<std::uint32_t>(value));
}

struct Sample {
    std::int32_t isRaceOn = 1;
    float maxRpm = 8000.0f;
    float idleRpm = 1000.0f;
    float currentRpm = 6500.0f;
    std::array<float, 4> slip{0.25f, -0.75f, 1.25f, -0.125f};
    std::int32_t drivetrain = 2;
    float speed = 42.5f;
    std::uint8_t accel = 200;
    std::uint8_t brake = 15;
    std::uint8_t gear = 5;
    std::int8_t steer = -30;
};

std::vector<std::uint8_t> buildPacket(std::size_t length, int shift,
                                      const Sample& sample) {
    std::vector<std::uint8_t> bytes(length, 0);
    writeInt32LE(bytes, 0, sample.isRaceOn);
    writeFloatLE(bytes, 8, sample.maxRpm);
    writeFloatLE(bytes, 12, sample.idleRpm);
    writeFloatLE(bytes, 16, sample.currentRpm);
    for (std::size_t wheel = 0; wheel < 4; ++wheel) {
        writeFloatLE(bytes, 84 + wheel * 4, sample.slip[wheel]);
    }
    writeInt32LE(bytes, 224, sample.drivetrain);
    const auto tail = static_cast<std::size_t>(shift);
    writeFloatLE(bytes, 244 + tail, sample.speed);
    bytes[303 + tail] = sample.accel;
    bytes[304 + tail] = sample.brake;
    bytes[307 + tail] = sample.gear;
    bytes[308 + tail] = std::bit_cast<std::uint8_t>(sample.steer);
    return bytes;
}

void verifyPacket(const ForzaDashPacket& packet, std::size_t length, int shift,
                  const Sample& sample) {
    assert(packet.length == length);
    assert(packet.shift == shift);
    assert(packet.isRaceOn == sample.isRaceOn);
    assert(packet.engineMaxRpm == sample.maxRpm);
    assert(packet.engineIdleRpm == sample.idleRpm);
    assert(packet.currentEngineRpm == sample.currentRpm);
    for (std::size_t wheel = 0; wheel < 4; ++wheel) {
        assert(packet.tireSlipRatio[wheel] == sample.slip[wheel]);
    }
    assert(packet.drivetrainType == sample.drivetrain);
    assert(packet.speed == sample.speed);
    assert(packet.accel == sample.accel);
    assert(packet.brake == sample.brake);
    assert(packet.gear == sample.gear);
    assert(packet.steer == sample.steer);
}

void testShiftTable() {
    assert(forzaDashShiftForLength(311) == 0);
    assert(forzaDashShiftForLength(324) == 12);
    assert(forzaDashShiftForLength(331) == 0);
    assert(!forzaDashShiftForLength(0));
    assert(!forzaDashShiftForLength(310));
    assert(!forzaDashShiftForLength(312));
    assert(!forzaDashShiftForLength(323));
    assert(!forzaDashShiftForLength(325));
    assert(!forzaDashShiftForLength(330));
    assert(!forzaDashShiftForLength(332));
    assert(!forzaDashShiftForLength(1024));
}

void test311And331UseOffsetZero() {
    const Sample sample{};
    for (const std::size_t length : {std::size_t{311}, std::size_t{331}}) {
        const auto bytes = buildPacket(length, 0, sample);
        const auto packet = parseForzaDashPacket(bytes);
        assert(packet.has_value());
        verifyPacket(*packet, length, 0, sample);
    }
}

void test324UsesTwelveByteShift() {
    Sample sample{};
    sample.speed = 88.25f;
    sample.accel = 123;
    sample.brake = 77;
    sample.gear = 6;
    sample.steer = -12;
    auto bytes = buildPacket(324, 12, sample);
    // Poison the unshifted tail offsets so a wrong offset would be caught.
    writeFloatLE(bytes, 244, -1234.0f);
    bytes[303] = 7;
    bytes[304] = 8;
    bytes[307] = 9;
    bytes[308] = 10;

    const auto packet = parseForzaDashPacket(bytes);
    assert(packet.has_value());
    verifyPacket(*packet, 324, 12, sample);
}

void testRejectsUnsupportedSizes() {
    for (const std::size_t length :
         {std::size_t{0}, std::size_t{1}, std::size_t{310}, std::size_t{312},
          std::size_t{323}, std::size_t{325}, std::size_t{330},
          std::size_t{332}, std::size_t{500}}) {
        std::vector<std::uint8_t> bytes(length, 0);
        assert(!parseForzaDashPacket(bytes).has_value());
    }
}

void testSignedAndBoundaryValues() {
    Sample sample{};
    sample.isRaceOn = 0;
    sample.maxRpm = 0.0f;
    sample.currentRpm = 0.0f;
    sample.drivetrain = -1;
    sample.gear = 255;
    sample.steer = -128;
    auto bytes = buildPacket(311, 0, sample);
    const auto packet = parseForzaDashPacket(bytes);
    assert(packet.has_value());
    assert(packet->isRaceOn == 0);
    assert(packet->drivetrainType == -1);
    assert(packet->gear == 255);
    assert(packet->steer == -128);
}

} // namespace

int main() {
    testShiftTable();
    test311And331UseOffsetZero();
    test324UsesTwelveByteShift();
    testRejectsUnsupportedSizes();
    testSignedAndBoundaryValues();
    std::cout << "forza telemetry tests passed\n";
    return 0;
}
