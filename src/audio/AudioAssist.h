#pragma once

#include "core/TriggerEffect.h"
#include "dualsense/DualSenseFeedback.h"

#include <array>
#include <chrono>
#include <cstddef>
#include <cstdint>
#include <memory>
#include <optional>
#include <string>
#include <string_view>

namespace asb::audio {

inline constexpr int kAudioAssistSampleRate = 48000;
inline constexpr unsigned kAudioAssistDefaultGainPercent = 100;
inline constexpr unsigned kAudioAssistMaximumGainPercent = 200;

inline constexpr double kLowBandLowHz = 30.0;
inline constexpr double kLowBandHighHz = 140.0;
inline constexpr double kHighBandLowHz = 140.0;
inline constexpr double kHighBandHighHz = 380.0;
inline constexpr double kAudioAssistNoiseFloor = 0.012;
inline constexpr double kAudioAssistSensitivity = 2.5;

inline constexpr std::uint8_t kAudioTriggerPressThreshold = 30;
inline constexpr std::uint8_t kAudioTriggerNormalType = 0x05;
inline constexpr std::uint8_t kAudioTriggerVibrationType = 0x26;
inline constexpr std::uint16_t kAudioTriggerMask = 0x03FF;
inline constexpr std::uint8_t kAudioTriggerLowBandFrequencyHz = 35;
inline constexpr std::uint8_t kAudioTriggerHighBandFrequencyHz = 120;

inline constexpr std::chrono::milliseconds kAudioNativeGripPriority{150};
inline constexpr std::chrono::milliseconds kAudioNativeTransientTriggerPriority{300};
inline constexpr std::chrono::milliseconds kAudioTriggerUpdateInterval{33};
inline constexpr double kAudioGateOpenRatio = 1.55;
inline constexpr double kAudioGateCloseRatio = 0.70;
inline constexpr double kAudioIdleThresholdSeconds = 4.0;
inline constexpr double kAudioIdleDecaySeconds = 0.25;
inline constexpr double kAudioIdleDecayFloor = 0.15;
inline constexpr double kAudioIdleRecoverySeconds = 0.35;

struct AudioAssistOptions {
    unsigned gainPercent = kAudioAssistDefaultGainPercent;
};

struct AudioAssistLevels {
    double lowLevel = 0.0;
    double highLevel = 0.0;

    bool operator==(const AudioAssistLevels&) const = default;
};

struct AudioAssistSnapshot {
    AudioAssistLevels levels{};
    std::uint64_t sequence = 0;
    std::uint32_t targetProcessId = 0;
    bool captureActive = false;
};

struct AudioAssistStats {
    std::uint64_t foregroundChanges = 0;
    std::uint64_t ignoredForegroundChanges = 0;
    std::uint64_t captureRestarts = 0;
    std::uint64_t captureFailures = 0;
    std::uint64_t capturedFrames = 0;
    std::uint64_t blocks = 0;
    std::uint64_t sequence = 0;
    std::uint32_t targetProcessId = 0;
    bool running = false;
    bool captureActive = false;
    std::string targetProcessName;
    std::string lastError;
    std::uint32_t lastErrorHresult = 0;
};

// Pure DSP path used by the capture worker and by unit tests. It is not
// thread-safe; AudioAssist serializes updates and publishes snapshots.
class AudioAssistDsp {
public:
    explicit AudioAssistDsp(int sampleRate = kAudioAssistSampleRate) noexcept;

    void reset() noexcept;
    void processSample(double mono) noexcept;
    void processStereo(const std::int16_t* interleavedStereo, std::size_t frames) noexcept;
    void processSilence(std::size_t frames) noexcept;

    [[nodiscard]] AudioAssistLevels levels() const noexcept;
    [[nodiscard]] bool lowGateOpen() const noexcept;
    [[nodiscard]] bool highGateOpen() const noexcept;
    [[nodiscard]] double lowIdleScale() const noexcept;
    [[nodiscard]] double highIdleScale() const noexcept;

private:
    struct Biquad {
        double b0 = 1.0;
        double b1 = 0.0;
        double b2 = 0.0;
        double a1 = 0.0;
        double a2 = 0.0;
        double z1 = 0.0;
        double z2 = 0.0;

        void reset() noexcept;
        double process(double input) noexcept;
    };

    struct Band {
        Biquad highPass;
        Biquad lowPass;
        double fastEnvelope = 0.0;
        double slowFloor = 0.0;
        bool gateOpen = false;
        double idleSeconds = 0.0;
        double idleScale = 1.0;
        double level = 0.0;
    };

    void configure() noexcept;
    void processBand(Band& band, double sample, double dt) noexcept;
    [[nodiscard]] static Biquad makeHighPass(double cutoff, double sampleRate) noexcept;
    [[nodiscard]] static Biquad makeLowPass(double cutoff, double sampleRate) noexcept;

    double sampleRate_ = static_cast<double>(kAudioAssistSampleRate);
    double attackCoefficient_ = 0.0;
    double releaseCoefficient_ = 0.0;
    double slowFloorCoefficient_ = 0.0;
    Band lowBand_;
    Band highBand_;
};

// Background process-loopback capture and DSP. The worker owns all WASAPI
// objects; BridgeCommand only polls the latest thread-safe snapshot and sends
// any synthetic feedback on its own thread.
class AudioAssist {
public:
    explicit AudioAssist(AudioAssistOptions options = {});
    ~AudioAssist();

    AudioAssist(const AudioAssist&) = delete;
    AudioAssist& operator=(const AudioAssist&) = delete;

    [[nodiscard]] bool start();
    void stop();
    [[nodiscard]] bool running() const noexcept;
    [[nodiscard]] AudioAssistSnapshot poll() const;
    [[nodiscard]] AudioAssistStats stats() const;

private:
    struct Impl;
    std::unique_ptr<Impl> impl_;
};

[[nodiscard]] std::wstring normalizeAudioAssistProcessName(std::wstring_view name);
[[nodiscard]] bool isIgnoredAudioAssistProcessName(std::wstring_view name) noexcept;

[[nodiscard]] dualsense::DualSenseFeedback makeAudioHapticFeedback(
    const AudioAssistLevels& levels,
    unsigned gainPercent = kAudioAssistDefaultGainPercent) noexcept;

[[nodiscard]] std::array<std::uint8_t, 11> makeAudioTriggerEffect(
    TriggerSide side,
    double level,
    unsigned gainPercent = kAudioAssistDefaultGainPercent) noexcept;

[[nodiscard]] std::array<std::uint8_t, 11> makeNormalAudioTriggerEffect() noexcept;

[[nodiscard]] bool nextAudioGateState(bool open, double ratio) noexcept;

// Native trigger effects that stay armed on the controller until the game or
// the user releases them. They must not be overwritten just because no new
// native frame arrived for 300 ms.
[[nodiscard]] bool isPersistentAudioNativeTriggerType(std::uint8_t type) noexcept;

// Per-side arbitration between native game trigger effects and synthetic
// audio-assist effects. Pure state so it can be unit-tested without hardware.
struct AudioTriggerAssistState {
    // Native ownership.
    bool nativeOwns = false;
    bool nativePersistent = false;
    std::uint8_t nativeType = 0;
    std::array<std::uint8_t, 11> nativeEffect{};
    std::int64_t nativeTick = 0;

    // Synthetic effect currently latched on the controller.
    bool ownActive = false;
    std::array<std::uint8_t, 11> lastEffect{};
    std::int64_t lastSentTick = 0;

    void reset() noexcept;

    // Records a native frame for this side. Returns true when a synthetic
    // effect was latched and the native frame cannot be translated: the caller
    // must send a synthetic Normal frame first so the stale synthetic effect
    // is not left on the controller.
    bool observeNative(const std::array<std::uint8_t, 11>& effect,
                       std::int64_t tick, bool translatable) noexcept;

    [[nodiscard]] bool nativeActive(
        std::int64_t nowTick,
        std::chrono::nanoseconds transientWindow = kAudioNativeTransientTriggerPriority) const noexcept;

    // Returns the synthetic effect to send on this tick, or nullopt.
    [[nodiscard]] std::optional<std::array<std::uint8_t, 11>> updateSynthetic(
        TriggerSide side, std::int64_t nowTick, bool pressed, double level,
        unsigned gainPercent,
        std::chrono::nanoseconds transientWindow = kAudioNativeTransientTriggerPriority,
        std::chrono::nanoseconds updateInterval = kAudioTriggerUpdateInterval) noexcept;

    // Release path (exit, mute, physical loss): returns Normal if a synthetic
    // effect was latched and clears all ownership state.
    [[nodiscard]] std::optional<std::array<std::uint8_t, 11>> clear() noexcept;
};

[[nodiscard]] bool hasNonZeroAudioGripActivity(
    const dualsense::DualSenseFeedback& feedback) noexcept;

enum class AudioGripAction {
    None,
    Inject,
    Release,
    Preempt,
};

struct AudioGripAssistState {
    bool syntheticActive = false;
    std::uint64_t lastSequence = 0;
    std::int64_t lastNativeTick = 0;

    void reset() noexcept;
    // Non-zero native feedback refreshes the priority window and preempts any
    // active synthetic grip stream. Zero-value frames never renew the window.
    bool observeNative(const dualsense::DualSenseFeedback& feedback,
                       std::int64_t tick) noexcept;
    [[nodiscard]] bool nativeActive(
        std::int64_t nowTick,
        std::chrono::nanoseconds window = kAudioNativeGripPriority) const noexcept;
};

[[nodiscard]] AudioGripAction updateAudioGripAssist(
    AudioGripAssistState& state, std::int64_t nowTick, bool captureActive,
    const AudioAssistLevels& levels, std::uint64_t sequence,
    std::chrono::nanoseconds priorityWindow = kAudioNativeGripPriority) noexcept;

} // namespace asb::audio
