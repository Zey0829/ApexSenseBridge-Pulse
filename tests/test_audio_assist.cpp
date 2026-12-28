#ifdef NDEBUG
#undef NDEBUG
#endif

#include "audio/AudioAssist.h"
#include "dualsense/AdaptiveTriggerTranslation.h"
#include "haptics/HapticProcessor.h"

#ifdef _WIN32
#include "dualsense/AdaptiveTriggerBridge.h"
#include "dualsense/EffectStrength.h"
#include "dualsense/RumbleBridge.h"
#include "flydigi/Apex5Device.h"
#include "flydigi/Apex5Protocol.h"
#include "platform/HidTransport.h"

#define WIN32_LEAN_AND_MEAN
#include <windows.h>
#endif

#include <algorithm>
#include <array>
#include <cassert>
#include <chrono>
#include <cmath>
#include <cstdint>
#include <deque>
#include <span>
#include <string>
#include <vector>

namespace {

constexpr double kTwoPi = 6.283185307179586;

void runTone(asb::audio::AudioAssistDsp& dsp,
             double frequencyHz,
             double amplitude,
             double seconds) {
    constexpr std::size_t kSampleRate = 48000;
    constexpr std::size_t kBlockFrames = 480;
    const std::size_t totalFrames =
        static_cast<std::size_t>(seconds * static_cast<double>(kSampleRate));
    std::vector<std::int16_t> block(kBlockFrames * 2, 0);
    for (std::size_t start = 0; start < totalFrames; start += kBlockFrames) {
        const std::size_t frames = (std::min)(kBlockFrames, totalFrames - start);
        for (std::size_t index = 0; index < frames; ++index) {
            const double time =
                static_cast<double>(start + index) / static_cast<double>(kSampleRate);
            const double value =
                std::clamp(amplitude * std::sin(kTwoPi * frequencyHz * time), -1.0, 1.0);
            const auto sample =
                static_cast<std::int16_t>(std::lround(value * 32767.0));
            block[index * 2] = sample;
            block[index * 2 + 1] = sample;
        }
        dsp.processStereo(block.data(), frames);
    }
}

void testIgnoredProcessNames() {
    using asb::audio::isIgnoredAudioAssistProcessName;
    using asb::audio::normalizeAudioAssistProcessName;

    assert(normalizeAudioAssistProcessName(L"C:\\Windows\\explorer.EXE") == L"explorer");
    assert(normalizeAudioAssistProcessName(L"SpaceStation.exe") == L"spacestation");

    assert(isIgnoredAudioAssistProcessName(L"explorer.exe"));
    assert(isIgnoredAudioAssistProcessName(L"ApplicationFrameHost.exe"));
    assert(isIgnoredAudioAssistProcessName(L"chrome.exe"));
    assert(isIgnoredAudioAssistProcessName(L"msedge.exe"));
    assert(isIgnoredAudioAssistProcessName(L"firefox.exe"));
    assert(isIgnoredAudioAssistProcessName(L"Discord.exe"));
    assert(isIgnoredAudioAssistProcessName(L"WeChat.exe"));
    assert(isIgnoredAudioAssistProcessName(L"ApexSenseBridgeTray.exe"));
    assert(isIgnoredAudioAssistProcessName(L"ApexSenseBridge.exe"));
    assert(isIgnoredAudioAssistProcessName(L"viiper.exe"));
    assert(isIgnoredAudioAssistProcessName(L"SpaceStation.exe"));
    assert(isIgnoredAudioAssistProcessName(L"Flydigi Space Station.exe"));
    assert(isIgnoredAudioAssistProcessName(L"steam.exe"));
    assert(isIgnoredAudioAssistProcessName(L"SteamWebHelper.exe"));
    assert(isIgnoredAudioAssistProcessName(L"Playnite.FullscreenApp.exe"));
    assert(isIgnoredAudioAssistProcessName(L"EpicGamesLauncher.exe"));
    assert(isIgnoredAudioAssistProcessName(L"GOGGalaxy.exe"));
    assert(isIgnoredAudioAssistProcessName(L"WallpaperEngine.exe"));
    assert(!isIgnoredAudioAssistProcessName(L"Cyberpunk2077.exe"));
    assert(!isIgnoredAudioAssistProcessName(L"eldenring.exe"));
    assert(!isIgnoredAudioAssistProcessName(L"game.exe"));
}

void testFrequencyBands() {
    asb::audio::AudioAssistDsp lowDsp;
    runTone(lowDsp, 80.0, 0.45, 0.6);
    const auto lowLevels = lowDsp.levels();
    assert(lowDsp.lowGateOpen());
    assert(lowLevels.lowLevel > 0.2);
    assert(lowLevels.lowLevel > lowLevels.highLevel * 1.5);
    assert(lowLevels.highLevel >= 0.0 && lowLevels.lowLevel <= 1.0 &&
           lowLevels.highLevel <= 1.0);

    asb::audio::AudioAssistDsp highDsp;
    runTone(highDsp, 260.0, 0.45, 0.6);
    const auto highLevels = highDsp.levels();
    assert(highDsp.highGateOpen());
    assert(highLevels.highLevel > 0.2);
    assert(highLevels.highLevel > highLevels.lowLevel * 1.5);
    assert(highLevels.lowLevel >= 0.0 && highLevels.highLevel <= 1.0);
}

void testSilenceAndTinySignals() {
    asb::audio::AudioAssistDsp silent;
    silent.processSilence(48000);
    const auto silentLevels = silent.levels();
    assert(silentLevels.lowLevel == 0.0 && silentLevels.highLevel == 0.0);
    assert(!silent.lowGateOpen() && !silent.highGateOpen());

    asb::audio::AudioAssistDsp tiny;
    runTone(tiny, 80.0, 0.01, 1.0);
    const auto tinyLevels = tiny.levels();
    assert(tinyLevels.lowLevel == 0.0 && tinyLevels.highLevel == 0.0);
    assert(!tiny.lowGateOpen() && !tiny.highGateOpen());
}

void testLoudSignals() {
    asb::audio::AudioAssistDsp lowDsp;
    runTone(lowDsp, 80.0, 1.0, 0.6);
    const auto lowLevels = lowDsp.levels();
    assert(lowLevels.lowLevel > 0.6);
    assert(lowLevels.lowLevel > lowLevels.highLevel);
    assert(lowLevels.lowLevel <= 1.0 && lowLevels.highLevel <= 1.0);

    asb::audio::AudioAssistDsp highDsp;
    runTone(highDsp, 260.0, 1.0, 0.6);
    const auto highLevels = highDsp.levels();
    assert(highLevels.highLevel > 0.6);
    assert(highLevels.highLevel > highLevels.lowLevel);
    assert(highLevels.lowLevel <= 1.0 && highLevels.highLevel <= 1.0);
}

void testLongSilenceDecay() {
    asb::audio::AudioAssistDsp dsp;
    runTone(dsp, 80.0, 0.8, 0.5);
    assert(dsp.levels().lowLevel > 0.4);
    dsp.processSilence(static_cast<std::size_t>(0.5 * 48000.0));
    assert(dsp.levels().lowLevel == 0.0 && dsp.levels().highLevel == 0.0);

    dsp.processSilence(static_cast<std::size_t>(4.5 * 48000.0));
    assert(dsp.levels().lowLevel == 0.0 && dsp.levels().highLevel == 0.0);
    assert(dsp.lowIdleScale() <= 0.150001);
    assert(dsp.lowIdleScale() >= 0.149999);
    assert(dsp.highIdleScale() <= 0.150001);
    assert(dsp.highIdleScale() >= 0.149999);
}

void testTriggerArbitrationPolicy() {
    using namespace asb;
    using namespace asb::audio;

    AudioTriggerAssistState state;
    std::array<std::uint8_t, 11> persistent{};
    persistent[0] = 0x22;
    persistent[1] = static_cast<std::uint8_t>(kAudioTriggerMask & 0xFFU);
    persistent[2] = static_cast<std::uint8_t>((kAudioTriggerMask >> 8U) & 0xFFU);
    persistent[3] = 0x36;
    assert(isPersistentAudioNativeTriggerType(0x21));
    assert(isPersistentAudioNativeTriggerType(0x22));
    assert(isPersistentAudioNativeTriggerType(0x23));
    assert(isPersistentAudioNativeTriggerType(0x27));
    assert(isPersistentAudioNativeTriggerType(0x26));
    assert(!isPersistentAudioNativeTriggerType(0x25));
    assert(!isPersistentAudioNativeTriggerType(0x05));

    const std::int64_t start = 1000;
    assert(!state.observeNative(persistent, start, true));
    assert(state.nativeOwns && state.nativePersistent);
    const auto transientNs = std::chrono::duration_cast<std::chrono::nanoseconds>(
        kAudioNativeTransientTriggerPriority).count();
    const auto after300 = start + transientNs + 1;
    assert(state.nativeActive(after300));
    assert(!state.updateSynthetic(TriggerSide::Left, after300, true, 0.5, 100));

    // Persistent native effects stay owned until an actual release, not after
    // an arbitrary 300 ms quiet window.
    const auto afterLong = after300 + 10'000'000'000LL;
    assert(state.nativeActive(afterLong));

    std::array<std::uint8_t, 11> normal{};
    normal[0] = kAudioTriggerNormalType;
    assert(!state.observeNative(normal, afterLong, true));
    assert(!state.nativeOwns);
    const auto resumed = state.updateSynthetic(TriggerSide::Left, afterLong + 1, true, 0.5, 100);
    assert(resumed.has_value() && (*resumed)[0] == kAudioTriggerVibrationType);

    // Mask 0 also releases native ownership, even for a persistent type.
    state.reset();
    assert(!state.observeNative(persistent, start, true));
    std::array<std::uint8_t, 11> maskZero = persistent;
    maskZero[1] = 0;
    maskZero[2] = 0;
    assert(!state.observeNative(maskZero, start + 1, true));
    assert(!state.nativeOwns);
    assert(state.updateSynthetic(TriggerSide::Left, start + 2, true, 0.5, 100).has_value());

    // A native Normal release arriving while the synthetic latch is still set
    // must clear the latch, so an unchanged synthetic level re-arms instead of
    // deduplicating against the stale effect.
    state.reset();
    assert(state.updateSynthetic(TriggerSide::Left, start, true, 0.5, 100).has_value());
    assert(!state.observeNative(persistent, start + 1, true));
    assert(!state.observeNative(normal, start + 2, true));
    const auto rearmed = state.updateSynthetic(TriggerSide::Left, start + 3, true, 0.5, 100);
    assert(rearmed.has_value() &&
           *rearmed == makeAudioTriggerEffect(TriggerSide::Left, 0.5, 100));

    // A transient native effect keeps the trigger for 300 ms and then yields.
    state.reset();
    std::array<std::uint8_t, 11> transient{};
    transient[0] = 0x25;
    transient[1] = static_cast<std::uint8_t>(kAudioTriggerMask & 0xFFU);
    transient[2] = static_cast<std::uint8_t>((kAudioTriggerMask >> 8U) & 0xFFU);
    assert(!state.observeNative(transient, start, true));
    assert(!state.nativePersistent);
    const auto transientExpired = start + transientNs + 1;
    assert(!state.nativeActive(transientExpired));
    assert(state.updateSynthetic(TriggerSide::Left, transientExpired, true, 0.5, 100).has_value());

    // 0x26 is an armed zone profile on the bridge: it stays owned past the
    // transient window until a real release arrives.
    state.reset();
    std::array<std::uint8_t, 11> vibrate{};
    vibrate[0] = kAudioTriggerVibrationType;
    vibrate[1] = static_cast<std::uint8_t>(kAudioTriggerMask & 0xFFU);
    vibrate[2] = static_cast<std::uint8_t>((kAudioTriggerMask >> 8U) & 0xFFU);
    vibrate[3] = 0x36;
    assert(!state.observeNative(vibrate, start, true));
    assert(state.nativePersistent);
    assert(state.nativeActive(afterLong));

    // An untranslatable native frame while the synthetic effect is latched
    // asks the caller to send Normal first and clears the synthetic latch.
    state.reset();
    assert(state.updateSynthetic(TriggerSide::Left, start, true, 0.5, 100).has_value());
    std::array<std::uint8_t, 11> unknown{};
    unknown[0] = 0x7F;
    unknown[1] = 0x01;
    assert(state.observeNative(unknown, start + 1, false));
    assert(!state.ownActive);
    assert(!state.updateSynthetic(TriggerSide::Left, start + 40'000'000LL, true, 0.5, 100));

    // Interleaved empty blocks are keep-alives on the bridge and must leave a
    // latched synthetic effect and its state alone.
    state.reset();
    assert(state.updateSynthetic(TriggerSide::Left, start, true, 0.5, 100).has_value());
    std::array<std::uint8_t, 11> empty{};
    assert(!state.observeNative(empty, start + 1, false));
    assert(state.ownActive);
    assert(!state.nativeOwns);
    const auto continued =
        state.updateSynthetic(TriggerSide::Left, start + 40'000'000LL, true, 0.9, 100);
    assert(continued.has_value() && (*continued)[0] == kAudioTriggerVibrationType);

    // An untranslatable zero-mask frame is still untranslatable: release the
    // synthetic latch and ask the caller for Normal first.
    state.reset();
    assert(state.updateSynthetic(TriggerSide::Left, start, true, 0.5, 100).has_value());
    std::array<std::uint8_t, 11> unknownZero{};
    unknownZero[0] = 0x7F;
    assert(state.observeNative(unknownZero, start + 1, false));
    assert(!state.ownActive);

    // 33 ms throttle, dedup and release paths.
    state.reset();
    const auto first = state.updateSynthetic(TriggerSide::Left, 100, true, 0.5, 100);
    assert(first.has_value() && (*first) == makeAudioTriggerEffect(TriggerSide::Left, 0.5, 100));
    assert(!state.updateSynthetic(TriggerSide::Left, 110, true, 0.5, 100));
    assert(!state.updateSynthetic(TriggerSide::Left, 110, true, 0.9, 100));
    const auto intervalNs = std::chrono::duration_cast<std::chrono::nanoseconds>(
        kAudioTriggerUpdateInterval).count();
    const auto throttled = state.updateSynthetic(
        TriggerSide::Left, 100 + intervalNs, true, 0.9, 100);
    assert(throttled.has_value() && (*throttled) == makeAudioTriggerEffect(TriggerSide::Left, 0.9, 100));

    const auto released = state.updateSynthetic(TriggerSide::Left, 200, false, 0.0, 100);
    assert(released.has_value() && (*released)[0] == kAudioTriggerNormalType);
    assert(!state.ownActive);
    assert(!state.updateSynthetic(TriggerSide::Left, 210, false, 0.0, 100));

    assert(state.updateSynthetic(TriggerSide::Left, 300, true, 0.5, 100).has_value());
    const auto muted = state.updateSynthetic(TriggerSide::Left, 400, true, 0.5, 0);
    assert(muted.has_value() && (*muted)[0] == kAudioTriggerNormalType);
    assert(!state.ownActive);

    assert(state.updateSynthetic(TriggerSide::Left, 500, true, 0.5, 100).has_value());
    const auto exited = state.clear();
    assert(exited.has_value() && (*exited)[0] == kAudioTriggerNormalType);
    assert(!state.ownActive && !state.nativeOwns);
    assert(!state.clear().has_value());
}

void testGripArbitrationPolicy() {
    using namespace asb;
    using namespace asb::audio;

    AudioGripAssistState state;
    dualsense::DualSenseFeedback zeroAudio{};
    zeroAudio.kind = dualsense::FeedbackKind::AudioHaptics;
    dualsense::DualSenseFeedback loudAudio = makeAudioHapticFeedback({1.0, 0.5}, 100);
    dualsense::DualSenseFeedback zeroRumble{};
    zeroRumble.kind = dualsense::FeedbackKind::HidOutput;
    zeroRumble.enableBits1 = 0x01;
    dualsense::DualSenseFeedback loudRumble = zeroRumble;
    loudRumble.rumbleLeft = 90;

    assert(!hasNonZeroAudioGripActivity(zeroAudio));
    assert(hasNonZeroAudioGripActivity(loudAudio));
    assert(!hasNonZeroAudioGripActivity(zeroRumble));
    assert(hasNonZeroAudioGripActivity(loudRumble));

    AudioAssistLevels levels{0.6, 0.2};
    assert(updateAudioGripAssist(state, 1000, true, levels, 7) == AudioGripAction::Inject);
    assert(state.syntheticActive);
    assert(updateAudioGripAssist(state, 1010, true, levels, 7) == AudioGripAction::None);

    // Zero-value native frames never refresh the priority window.
    assert(!state.observeNative(zeroAudio, 1100));
    assert(!state.observeNative(zeroRumble, 1200));
    assert(state.lastNativeTick == 0);
    assert(state.syntheticActive);
    assert(updateAudioGripAssist(state, 1200, true, levels, 8) == AudioGripAction::Inject);

    // A real native grip frame preempts immediately and only reports Preempt
    // once.
    assert(state.observeNative(loudRumble, 1300));
    assert(state.nativeActive(1300));
    assert(updateAudioGripAssist(state, 1310, true, levels, 9) == AudioGripAction::Preempt);
    assert(!state.syntheticActive);
    assert(updateAudioGripAssist(state, 1320, true, levels, 10) == AudioGripAction::None);
    const auto gripNs = std::chrono::duration_cast<std::chrono::nanoseconds>(
        kAudioNativeGripPriority).count();
    const auto afterWindow = 1300 + gripNs + 1;
    assert(updateAudioGripAssist(state, afterWindow, true, levels, 11) ==
           AudioGripAction::Inject);

    // The window expires 150 ms after the last non-zero native frame.
    assert(!state.nativeActive(afterWindow));

    // Losing the audio signal releases the synthetic grip.
    assert(updateAudioGripAssist(state, afterWindow + 1, false, {}, 12) ==
           AudioGripAction::Release);
    assert(!state.syntheticActive);
    assert(updateAudioGripAssist(state, afterWindow + 2, false, {}, 13) ==
           AudioGripAction::None);
}

void testGateHysteresisAndIdleOutput() {
    using namespace asb::audio;

    assert(!nextAudioGateState(false, 1.54));
    assert(nextAudioGateState(false, 1.55));
    assert(nextAudioGateState(true, 1.20));
    assert(!nextAudioGateState(true, 0.70));
    assert(nextAudioGateState(true, 0.71));

    AudioAssistDsp dsp;
    runTone(dsp, 80.0, 0.8, 0.5);
    const double activeLevel = dsp.levels().lowLevel;
    assert(activeLevel > 0.4);
    dsp.processSilence(static_cast<std::size_t>(4.5 * 48000.0));
    assert(dsp.lowIdleScale() <= 0.150001);

    // A weak residual above the noise floor must not reset the decay while the
    // gate is closed.
    runTone(dsp, 80.0, 0.01, 0.3);
    assert(!dsp.lowGateOpen());
    assert(dsp.lowIdleScale() <= 0.150001);

    // Reopening the gate ramps the level back instead of snapping to full
    // strength on the first loud frame.
    runTone(dsp, 80.0, 0.8, 0.02);
    const double earlyLevel = dsp.levels().lowLevel;
    assert(earlyLevel > 0.0);
    assert(earlyLevel < activeLevel * 0.6);
    assert(dsp.lowIdleScale() < 0.5);

    runTone(dsp, 80.0, 0.8, 1.5);
    const double recoveredLevel = dsp.levels().lowLevel;
    assert(dsp.lowIdleScale() > 0.95);
    assert(recoveredLevel > activeLevel * 0.9);
}

void testGripFeedbackSynthesis() {
    using asb::audio::makeAudioHapticFeedback;

    const auto feedback =
        makeAudioHapticFeedback({0.5, 0.25}, 100);
    assert(feedback.kind == asb::dualsense::FeedbackKind::AudioHaptics);
    assert(feedback.leftEnergy == 32768 && feedback.leftPeak == 32768 &&
           feedback.leftTransient == 32768);
    assert(feedback.rightEnergy == 16384 && feedback.rightPeak == 16384 &&
           feedback.rightTransient == 16384);

    const auto boosted =
        makeAudioHapticFeedback({0.5, 0.25}, 200);
    assert(boosted.leftEnergy == 65535 && boosted.leftPeak == 65535 &&
           boosted.leftTransient == 65535);
    assert(boosted.rightEnergy == 32768 && boosted.rightPeak == 32768 &&
           boosted.rightTransient == 32768);

    const auto muted = makeAudioHapticFeedback({1.0, 1.0}, 0);
    assert(muted.leftEnergy == 0 && muted.rightEnergy == 0);

    asb::haptics::HapticProcessor processor;
    const auto active = processor.process(makeAudioHapticFeedback({1.0, 0.0}, 100));
    assert(active.lowFrequency > 0 && active.highFrequency == 0);
    const auto quiet = processor.process(makeAudioHapticFeedback({0.0, 0.0}, 100));
    assert(quiet.lowFrequency == 0 && quiet.highFrequency == 0);
}

void testTriggerEffectSynthesisAndTranslation() {
    using namespace asb;
    using namespace asb::audio;

    const auto leftFull = makeAudioTriggerEffect(TriggerSide::Left, 1.0, 100);
    assert(leftFull[0] == kAudioTriggerVibrationType);
    const unsigned mask = static_cast<unsigned>(leftFull[1]) |
                          (static_cast<unsigned>(leftFull[2]) << 8U);
    assert(mask == kAudioTriggerMask);
    assert(leftFull[9] == kAudioTriggerLowBandFrequencyHz);
    assert(!dualsense::describeZoneEmulation(leftFull).has_value());
    const auto leftTranslation =
        dualsense::translateAdaptiveTrigger(TriggerSide::Left, leftFull, 0);
    assert(leftTranslation.has_value());
    assert(leftTranslation->side == TriggerSide::Left);
    assert(leftTranslation->mode == TriggerMode::RecoilRattle);
    assert((leftTranslation->params == std::array<std::uint8_t, 5>{0, 1, 80, 35, 0}));

    const auto rightFull = makeAudioTriggerEffect(TriggerSide::Right, 1.0, 100);
    assert(rightFull[9] == kAudioTriggerHighBandFrequencyHz);
    assert(!dualsense::describeZoneEmulation(rightFull).has_value());
    const auto rightTranslation =
        dualsense::translateAdaptiveTrigger(TriggerSide::Right, rightFull, 0);
    assert(rightTranslation.has_value());
    assert(rightTranslation->side == TriggerSide::Right);
    assert(rightTranslation->mode == TriggerMode::RecoilRattle);
    assert((rightTranslation->params == std::array<std::uint8_t, 5>{0, 1, 80, 120, 0}));

    const auto mid = makeAudioTriggerEffect(TriggerSide::Left, 0.4, 100);
    const auto midTranslation =
        dualsense::translateAdaptiveTrigger(TriggerSide::Left, mid, 0);
    assert(midTranslation.has_value());
    assert(midTranslation->mode == TriggerMode::RecoilRattle);
    assert(midTranslation->params[2] == 40 && midTranslation->params[3] == 35);

    const auto boosted = makeAudioTriggerEffect(TriggerSide::Right, 0.4, 200);
    const auto boostedTranslation =
        dualsense::translateAdaptiveTrigger(TriggerSide::Right, boosted, 0);
    assert(boostedTranslation.has_value());
    assert(boostedTranslation->params[2] == 70 &&
           boostedTranslation->params[3] == 120);

    const auto reduced = makeAudioTriggerEffect(TriggerSide::Left, 0.4, 50);
    const auto reducedTranslation =
        dualsense::translateAdaptiveTrigger(TriggerSide::Left, reduced, 0);
    assert(reducedTranslation.has_value());
    assert(reducedTranslation->params[2] == 20 &&
           reducedTranslation->params[3] == 35);

    const auto silent = makeAudioTriggerEffect(TriggerSide::Left, 0.0, 100);
    assert(silent[0] == kAudioTriggerNormalType);
    const auto silentTranslation =
        dualsense::translateAdaptiveTrigger(TriggerSide::Left, silent, 0);
    assert(silentTranslation.has_value());
    assert(silentTranslation->mode == TriggerMode::Normal);

    const auto zeroGain = makeAudioTriggerEffect(TriggerSide::Right, 1.0, 0);
    assert(zeroGain[0] == kAudioTriggerNormalType);
    const auto zeroGainTranslation =
        dualsense::translateAdaptiveTrigger(TriggerSide::Right, zeroGain, 0);
    assert(zeroGainTranslation.has_value());
    assert(zeroGainTranslation->mode == TriggerMode::Normal);

    const auto normal = makeNormalAudioTriggerEffect();
    assert(normal[0] == kAudioTriggerNormalType);
    const auto normalTranslation =
        dualsense::translateAdaptiveTrigger(TriggerSide::Left, normal, 0);
    assert(normalTranslation.has_value());
    assert(normalTranslation->mode == TriggerMode::Normal);
}

#ifdef _WIN32
class FakeTransport final : public asb::platform::HidTransport {
public:
    FakeTransport() {
        info_.vendorId = asb::flydigi::kVendorId;
        info_.productId = 0x2501;
        info_.usagePage = asb::flydigi::kVendorUsagePage;
        info_.inputReportLength = 32;
        info_.outputReportLength = 32;
    }

    [[nodiscard]] bool isOpen() const noexcept override { return true; }
    [[nodiscard]] const asb::HidDeviceInfo& info() const noexcept override { return info_; }

    bool writeOutputReport(std::span<const std::uint8_t> report,
                           std::string&) override {
        writes.emplace_back(report.begin(), report.end());
        if (report.size() > 3 && report[3] == asb::flydigi::kCmdGetInfo) {
            std::array<std::uint8_t, 32> reply{};
            reply[0] = asb::flydigi::kReportIdIn;
            reply[1] = asb::flydigi::kMagic0;
            reply[2] = asb::flydigi::kMagic1;
            reply[3] = asb::flydigi::kCmdGetInfo;
            reply[4] = 1;
            reply[6] = 128;
            reply[7] = 2;
            replies_.push_back(reply);
        }
        return true;
    }

    asb::platform::HidReadStatus readInputReport(
        std::span<std::uint8_t> report,
        std::chrono::milliseconds,
        std::size_t& bytesRead,
        std::string&) override {
        bytesRead = 0;
        if (replies_.empty()) return asb::platform::HidReadStatus::Timeout;
        const auto reply = replies_.front();
        replies_.pop_front();
        bytesRead = (std::min)(report.size(), reply.size());
        std::copy_n(reply.begin(), bytesRead, report.begin());
        return asb::platform::HidReadStatus::Data;
    }

    std::vector<std::vector<std::uint8_t>> writes;

private:
    asb::HidDeviceInfo info_{};
    std::deque<std::array<std::uint8_t, 32>> replies_;
};

void testAdaptiveBridgeConsumesSyntheticFrames() {
    using namespace asb;
    using namespace asb::audio;

    auto* transport = new FakeTransport();
    flydigi::Apex5Device device{flydigi::TransportPtr(transport)};
    std::string error;
    assert(device.verifyIdentity(error));
    assert(device.identity().has_value());
    assert(device.identity()->isApex5());

    dualsense::AdaptiveTriggerBridge bridge(device, 100, true);
    dualsense::DualSenseFeedback frame{};
    frame.kind = dualsense::FeedbackKind::HidOutput;
    frame.enableBits1 = 0x08;
    frame.leftTriggerEffect = makeAudioTriggerEffect(TriggerSide::Left, 0.4, 100);
    const auto leftBefore = transport->writes.size();
    bridge.handle(frame);
    assert(transport->writes.size() == leftBefore + 1);
    const auto& leftReport = transport->writes.back();
    assert(leftReport.size() == flydigi::kReportSize);
    assert(leftReport[3] == flydigi::kCmdSetForceTrigger);
    assert(leftReport[6] == static_cast<std::uint8_t>(TriggerSide::Left));
    assert(leftReport[7] == static_cast<std::uint8_t>(TriggerMode::RecoilRattle));
    assert(leftReport[8] == 0 && leftReport[9] == 1 && leftReport[10] == 40 &&
           leftReport[11] == 35 && leftReport[12] == 0);

    frame.leftTriggerEffect = makeNormalAudioTriggerEffect();
    const auto clearBefore = transport->writes.size();
    bridge.handle(frame);
    assert(transport->writes.size() == clearBefore + 1);
    assert(transport->writes.back()[7] ==
           static_cast<std::uint8_t>(TriggerMode::Normal));
    assert(!bridge.failed());

    frame.enableBits1 = 0x04;
    frame.rightTriggerEffect = makeAudioTriggerEffect(TriggerSide::Right, 1.0, 100);
    const auto rightBefore = transport->writes.size();
    bridge.handle(frame);
    assert(transport->writes.size() == rightBefore + 1);
    const auto& rightReport = transport->writes.back();
    assert(rightReport[6] == static_cast<std::uint8_t>(TriggerSide::Right));
    assert(rightReport[7] == static_cast<std::uint8_t>(TriggerMode::RecoilRattle));
    assert(rightReport[8] == 0 && rightReport[9] == 1 && rightReport[10] == 80 &&
           rightReport[11] == 120 && rightReport[12] == 0);
}

void testSyntheticFramesBypassNativeState() {
    using namespace asb;
    using namespace asb::audio;

    auto* transport = new FakeTransport();
    flydigi::Apex5Device device{flydigi::TransportPtr(transport)};
    std::string error;
    assert(device.verifyIdentity(error));
    dualsense::AdaptiveTriggerBridge bridge(device, 100, true);

    // Arm a bow profile on the left trigger as native game input.
    dualsense::DualSenseFeedback native{};
    native.kind = dualsense::FeedbackKind::HidOutput;
    native.enableBits1 = 0x08;
    native.leftTriggerEffect[0] = 0x22;
    native.leftTriggerEffect[1] = 0x1F;
    native.leftTriggerEffect[2] = 0x00;
    native.leftTriggerEffect[3] = 0x36;
    assert(dualsense::describeBowEmulation(TriggerSide::Left, native.leftTriggerEffect).has_value());
    bridge.handle(native);
    const auto nativeStats = bridge.stats();
    assert(nativeStats.active == 1);
    assert(nativeStats.lastActiveLeftDualSenseType == 0x22);
    assert(nativeStats.lastLeftDualSenseType == 0x22);
    assert(!nativeStats.leftBlocks.empty());

    // Synthetic audio frames must not enter the block log, change native
    // diagnostics or touch armed bow emulation.
    dualsense::DualSenseFeedback synthetic{};
    synthetic.kind = dualsense::FeedbackKind::HidOutput;
    synthetic.synthetic = true;
    synthetic.enableBits1 = 0x08;
    synthetic.leftTriggerEffect = makeAudioTriggerEffect(TriggerSide::Left, 0.4, 100);
    const auto syntheticBefore = transport->writes.size();
    bridge.handle(synthetic);
    assert(transport->writes.size() == syntheticBefore + 1);
    assert(transport->writes.back()[7] ==
           static_cast<std::uint8_t>(TriggerMode::RecoilRattle));
    const auto syntheticStats = bridge.stats();
    assert(syntheticStats.translated == nativeStats.translated);
    assert(syntheticStats.active == nativeStats.active);
    assert(syntheticStats.normal == nativeStats.normal);
    assert(syntheticStats.deduplicated == nativeStats.deduplicated);
    assert(syntheticStats.lastActiveLeftDualSenseType ==
           nativeStats.lastActiveLeftDualSenseType);
    assert(syntheticStats.lastLeftDualSenseType == nativeStats.lastLeftDualSenseType);
    assert(syntheticStats.leftBlocks == nativeStats.leftBlocks);

    // The bow profile only trusted the native frame; a subsequent position
    // update must still rupture it. Reset would show as Race being sent.
    const auto beforePosition = transport->writes.size();
    bridge.updateTriggerPositions(255, 0);
    assert(transport->writes.size() == beforePosition + 1);
    assert(transport->writes.back()[7] ==
           static_cast<std::uint8_t>(TriggerMode::SniperBreak));
}

void testSyntheticTriggerStrengthFollowsLiveTuning() {
    using namespace asb;
    using namespace asb::audio;

    auto* transport = new FakeTransport();
    flydigi::Apex5Device device{flydigi::TransportPtr(transport)};
    std::string error;
    assert(device.verifyIdentity(error));
    dualsense::AdaptiveTriggerBridge bridge(device, 100, true);

    // Seed a native raw effect so a stale replay would be observable.
    dualsense::DualSenseFeedback native{};
    native.kind = dualsense::FeedbackKind::HidOutput;
    native.enableBits1 = 0x08;
    native.leftTriggerEffect = {1, 25, 40};
    bridge.handle(native);
    assert(transport->writes.back()[7] == static_cast<std::uint8_t>(TriggerMode::Race));
    const auto nativeStats = bridge.stats();

    dualsense::DualSenseFeedback synthetic{};
    synthetic.kind = dualsense::FeedbackKind::HidOutput;
    synthetic.synthetic = true;
    synthetic.enableBits1 = 0x08;
    synthetic.leftTriggerEffect = makeAudioTriggerEffect(TriggerSide::Left, 0.4, 100);
    bridge.handle(synthetic);
    assert(transport->writes.back()[7] ==
           static_cast<std::uint8_t>(TriggerMode::RecoilRattle));
    assert(transport->writes.back()[10] == 40);

    // Live trigger strength must rescale the synthetic effect, not replay the
    // previous native raw command over it.
    bridge.setStrengthPercent(50);
    assert(transport->writes.back()[7] ==
           static_cast<std::uint8_t>(TriggerMode::RecoilRattle));
    assert(transport->writes.back()[10] == 20);

    // Trigger-off arrives as strength 0, and restoring strength resumes the
    // synthetic effect while preserving native diagnostics.
    bridge.setStrengthPercent(0);
    assert(transport->writes.back()[7] ==
           static_cast<std::uint8_t>(TriggerMode::Normal));
    bridge.setStrengthPercent(100);
    assert(transport->writes.back()[7] ==
           static_cast<std::uint8_t>(TriggerMode::RecoilRattle));
    assert(transport->writes.back()[10] == 40);

    const auto afterSyntheticStrength = bridge.stats();
    assert(afterSyntheticStrength.lastActiveLeftDualSenseType ==
           nativeStats.lastActiveLeftDualSenseType);
    assert(afterSyntheticStrength.lastActiveLeftCommand ==
           nativeStats.lastActiveLeftCommand);
    assert(afterSyntheticStrength.translated == nativeStats.translated);

    synthetic.leftTriggerEffect = makeNormalAudioTriggerEffect();
    bridge.handle(synthetic);
    assert(transport->writes.back()[7] ==
           static_cast<std::uint8_t>(TriggerMode::Normal));
    const auto writesAfterRelease = transport->writes.size();
    bridge.setStrengthPercent(50);
    assert(transport->writes.size() == writesAfterRelease);
}

void testAudioGripObeysLiveStrengthAndMute() {
    using namespace asb;
    using namespace asb::audio;

    auto* transport = new FakeTransport();
    flydigi::Apex5Device device{flydigi::TransportPtr(transport)};
    std::string error;
    assert(device.verifyIdentity(error));
    dualsense::RumbleBridge bridge(device, {}, 100);
    bridge.handle(makeAudioHapticFeedback({1.0, 0.5}, 100));
    assert(transport->writes.back()[3] == flydigi::kCmdSetRumble);
    const auto fullLow = transport->writes.back()[5];
    const auto fullHigh = transport->writes.back()[6];
    assert(fullLow > 0 && fullHigh > 0);

    bridge.setStrengthPercent(50);
    assert(transport->writes.back()[5] ==
           dualsense::scaleRumbleStrength(fullLow, 50));
    assert(transport->writes.back()[6] ==
           dualsense::scaleRumbleStrength(fullHigh, 50));

    // Grip mute is delivered as zero vibration strength.
    bridge.setStrengthPercent(0);
    assert(transport->writes.back()[5] == 0 && transport->writes.back()[6] == 0);

    bridge.setStrengthPercent(100);
    assert(transport->writes.back()[5] == fullLow);
    assert(transport->writes.back()[6] == fullHigh);
}

void testRumbleClearAudioIsImmediate() {
    using namespace asb;
    using namespace asb::audio;

    auto* transport = new FakeTransport();
    flydigi::Apex5Device device{flydigi::TransportPtr(transport)};
    std::string error;
    assert(device.verifyIdentity(error));
    dualsense::RumbleBridge bridge(device);

    const auto before = transport->writes.size();
    bridge.handle(makeAudioHapticFeedback({1.0, 0.5}, 100));
    assert(transport->writes.size() == before + 1);
    assert(transport->writes.back()[3] == flydigi::kCmdSetRumble);
    assert(transport->writes.back()[5] != 0 || transport->writes.back()[6] != 0);

    // No poll(), no sleep: preemption must zero the output immediately.
    const auto beforeClear = transport->writes.size();
    bridge.clearAudio();
    assert(transport->writes.size() == beforeClear + 1);
    assert(transport->writes.back()[3] == flydigi::kCmdSetRumble);
    assert(transport->writes.back()[5] == 0 && transport->writes.back()[6] == 0);
    const auto stats = bridge.stats();
    assert(stats.audioTimeouts == 0);
    assert(stats.stops >= 1);
    assert(stats.lastLowFrequency == 0 && stats.lastHighFrequency == 0);

    // A second clear is a no-op.
    const auto afterClear = transport->writes.size();
    bridge.clearAudio();
    assert(transport->writes.size() == afterClear);
}
#endif

void testAudioAssistIdleObject() {
    asb::audio::AudioAssist assist;
    assert(!assist.running());
    const auto snapshot = assist.poll();
    assert(snapshot.levels.lowLevel == 0.0 && snapshot.levels.highLevel == 0.0);
    assert(!snapshot.captureActive);
    const auto stats = assist.stats();
    assert(!stats.running && !stats.captureActive);
}

} // namespace

int main() {
    testIgnoredProcessNames();
    testFrequencyBands();
    testSilenceAndTinySignals();
    testLoudSignals();
    testLongSilenceDecay();
    testGripFeedbackSynthesis();
    testTriggerEffectSynthesisAndTranslation();
    testTriggerArbitrationPolicy();
    testGripArbitrationPolicy();
    testGateHysteresisAndIdleOutput();
#ifdef _WIN32
    testAdaptiveBridgeConsumesSyntheticFrames();
    testSyntheticFramesBypassNativeState();
    testSyntheticTriggerStrengthFollowsLiveTuning();
    testAudioGripObeysLiveStrengthAndMute();
    testRumbleClearAudioIsImmediate();
#endif
    testAudioAssistIdleObject();
    return 0;
}
