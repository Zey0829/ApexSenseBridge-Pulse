#include "audio/AudioAssist.h"

#include <algorithm>
#include <atomic>
#include <chrono>
#include <cmath>
#include <cstdio>
#include <memory>
#include <mutex>
#include <new>
#include <string>
#include <thread>
#include <utility>
#include <vector>

#ifdef _WIN32
#define WIN32_LEAN_AND_MEAN
#ifndef NOMINMAX
#define NOMINMAX
#endif
#include <windows.h>
#include <tlhelp32.h>
#include <objbase.h>
#include <mmdeviceapi.h>
#include <audioclient.h>
#include <audioclientactivationparams.h>
#include <mmsystem.h>
#endif

namespace asb::audio {
namespace {

constexpr double kPi = 3.14159265358979323846;
constexpr double kButterworthQ = 0.7071067811865476;
constexpr double kAttackSeconds = 0.007;
constexpr double kReleaseSeconds = 0.055;
constexpr double kSlowFloorSeconds = 0.5;

constexpr std::wstring_view kIgnoredProcessNames[] = {
    L"explorer", L"applicationframehost", L"systemsettings", L"searchhost",
    L"searchapp", L"startmenuexperiencehost", L"shellexperiencehost",
    L"textinputhost", L"lockapp", L"dwm", L"taskmgr", L"cmd", L"powershell",
    L"pwsh", L"windowsterminal", L"conhost", L"svchost", L"csrss", L"winlogon",
    L"wininit", L"services", L"smss", L"lsass", L"fontdrvhost", L"sihost",
    L"runtimebroker", L"ctfmon", L"tabtip", L"gamebar", L"gamebarftserver",
    L"xboxgamebar", L"xboxgamebarwidgets", L"nvidia share", L"radeonsoftware",
    L"chrome", L"msedge", L"firefox", L"brave", L"opera", L"vivaldi",
    L"iexplore", L"arc", L"thorium", L"chromium", L"discord", L"discordcanary",
    L"discordptb", L"telegram", L"whatsapp", L"wechat", L"weixin", L"qq",
    L"qqnt", L"tim", L"kook", L"teams", L"ms-teams", L"slack", L"zoom",
    L"skype", L"line", L"dingtalk", L"feishu", L"lark", L"apexsensebridge",
    L"apexsensebridgetray", L"apexsensebridgecontrol", L"apexsensebridgeupdater",
    L"viiper", L"spacestation", L"flydigi space station",
    L"flydigi space station service", L"flydigi-spacestation",
    L"steam", L"steamwebhelper", L"steamservice", L"steamerrorreporter",
    L"playnite", L"playnitefullscreen", L"playnite.fullscreenapp",
    L"playnite.desktopapp",
    L"epicgameslauncher", L"epicwebhelper",
    L"eadesktop", L"ealauncher", L"origin", L"ea app", L"goggalaxy",
    L"galaxyclient", L"galaxyclient helper", L"ubisoftconnect", L"upc",
    L"uplay", L"battlenet", L"blizzard error", L"riotclient",
    L"riotclientservices", L"riotclientux", L"launcher", L"wallpaperengine",
    L"microsoftstore", L"winrar", L"7zfm", L"notepad", L"calc", L"mspaint",
    L"settings", L"photos", L"musicbee", L"spotify", L"vlc", L"obs64",
};

std::uint16_t mapAudioLevelToU16(double level, double gain) noexcept {
    if (!(level > 0.0) || !std::isfinite(level)) return 0;
    const double scaled = std::clamp(level * gain, 0.0, 1.0);
    return static_cast<std::uint16_t>(
        std::clamp<long>(std::lround(scaled * 65535.0), 0, 65535));
}

} // namespace

std::wstring normalizeAudioAssistProcessName(std::wstring_view name) {
    std::size_t start = 0;
    for (std::size_t index = 0; index < name.size(); ++index) {
        if (name[index] == L'/' || name[index] == L'\\') start = index + 1;
    }
    std::wstring result;
    result.reserve(name.size() - start);
    for (std::size_t index = start; index < name.size(); ++index) {
        wchar_t character = name[index];
        if (character >= L'A' && character <= L'Z') {
            character = static_cast<wchar_t>(character - L'A' + L'a');
        }
        result.push_back(character);
    }
    while (!result.empty() && (result.back() == L' ' || result.back() == L'\t')) {
        result.pop_back();
    }
    if (result.size() >= 4 && result.compare(result.size() - 4, 4, L".exe") == 0) {
        result.resize(result.size() - 4);
    }
    return result;
}

bool isIgnoredAudioAssistProcessName(std::wstring_view name) noexcept {
    try {
        const std::wstring normalized = normalizeAudioAssistProcessName(name);
        if (normalized.empty()) return true;
        for (const auto ignored : kIgnoredProcessNames) {
            if (normalized == ignored) return true;
        }
        return false;
    } catch (...) {
        return true;
    }
}

dualsense::DualSenseFeedback makeAudioHapticFeedback(
    const AudioAssistLevels& levels, unsigned gainPercent) noexcept {
    const double gain = std::clamp(static_cast<double>(gainPercent) / 100.0, 0.0, 2.0);
    const std::uint16_t left = mapAudioLevelToU16(levels.lowLevel, gain);
    const std::uint16_t right = mapAudioLevelToU16(levels.highLevel, gain);
    dualsense::DualSenseFeedback feedback{};
    feedback.kind = dualsense::FeedbackKind::AudioHaptics;
    feedback.leftEnergy = left;
    feedback.leftPeak = left;
    feedback.leftTransient = left;
    feedback.rightEnergy = right;
    feedback.rightPeak = right;
    feedback.rightTransient = right;
    return feedback;
}

std::array<std::uint8_t, 11> makeNormalAudioTriggerEffect() noexcept {
    std::array<std::uint8_t, 11> effect{};
    effect[0] = kAudioTriggerNormalType;
    return effect;
}

std::array<std::uint8_t, 11> makeAudioTriggerEffect(
    TriggerSide side, double level, unsigned gainPercent) noexcept {
    const double gain = std::clamp(static_cast<double>(gainPercent) / 100.0, 0.0, 2.0);
    const double scaled = (std::isfinite(level) && level > 0.0)
        ? std::clamp(level * gain, 0.0, 1.0)
        : 0.0;
    if (scaled <= 0.0) return makeNormalAudioTriggerEffect();

    const long rounded = std::clamp<long>(std::lround(scaled * 7.0) + 1L, 1L, 8L);
    const std::uint32_t code = static_cast<std::uint32_t>(rounded - 1L) & 0x07U;
    std::uint32_t packed = 0;
    for (unsigned zone = 0; zone < 10; ++zone) {
        packed |= code << (zone * 3U);
    }

    std::array<std::uint8_t, 11> effect{};
    effect[0] = kAudioTriggerVibrationType;
    effect[1] = static_cast<std::uint8_t>(kAudioTriggerMask & 0xFFU);
    effect[2] = static_cast<std::uint8_t>((kAudioTriggerMask >> 8U) & 0xFFU);
    effect[3] = static_cast<std::uint8_t>(packed & 0xFFU);
    effect[4] = static_cast<std::uint8_t>((packed >> 8U) & 0xFFU);
    effect[5] = static_cast<std::uint8_t>((packed >> 16U) & 0xFFU);
    effect[6] = static_cast<std::uint8_t>((packed >> 24U) & 0xFFU);
    effect[9] = side == TriggerSide::Left ? kAudioTriggerLowBandFrequencyHz
                                          : kAudioTriggerHighBandFrequencyHz;
    return effect;
}

bool nextAudioGateState(bool open, double ratio) noexcept {
    if (!std::isfinite(ratio)) return false;
    if (!open) return ratio >= kAudioGateOpenRatio;
    return ratio > kAudioGateCloseRatio;
}

bool isPersistentAudioNativeTriggerType(std::uint8_t type) noexcept {
    return type == 0x21 || type == 0x22 || type == 0x23 || type == 0x26 || type == 0x27;
}

void AudioTriggerAssistState::reset() noexcept {
    *this = AudioTriggerAssistState{};
}

bool AudioTriggerAssistState::observeNative(
    const std::array<std::uint8_t, 11>& effect, std::int64_t tick,
    bool translatable) noexcept {
    const std::uint8_t type = effect[0];
    const unsigned mask = static_cast<unsigned>(effect[1]) |
                          (static_cast<unsigned>(effect[2]) << 8U);

    // Empty blocks are keep-alives on the bridge: it neither rewrites the
    // native effect nor clears a latched synthetic effect.
    if (type == 0) return false;

    if (!translatable) {
        // The bridge cannot apply this frame. If a synthetic effect is still
        // latched on the controller the native frame leaves it there; ask the
        // caller to send Normal first so a stale 0x26 cannot stick.
        const bool releaseSynthetic = ownActive;
        ownActive = false;
        lastEffect = {};
        lastSentTick = tick;
        nativeOwns = true;
        nativePersistent = isPersistentAudioNativeTriggerType(type);
        nativeType = type;
        nativeEffect = effect;
        nativeTick = tick;
        return releaseSynthetic;
    }

    // Normal or a zero mask is a real release: the bridge writes Normal, so
    // both native ownership and any synthetic latch end here.
    if (type == kAudioTriggerNormalType || mask == 0) {
        nativeOwns = false;
        nativePersistent = false;
        nativeType = type;
        nativeEffect = effect;
        nativeTick = tick;
        // The native release also clears any synthetic latch the bridge was
        // tracking. Otherwise a following synthetic update with the same level
        // would deduplicate against the stale lastEffect and never re-arm.
        ownActive = false;
        lastEffect = {};
        lastSentTick = tick;
        return false;
    }

    nativeOwns = true;
    nativePersistent = isPersistentAudioNativeTriggerType(type);
    nativeType = type;
    nativeEffect = effect;
    nativeTick = tick;
    return false;
}

bool AudioTriggerAssistState::nativeActive(
    std::int64_t nowTick,
    std::chrono::nanoseconds transientWindow) const noexcept {
    if (!nativeOwns) return false;
    if (nativePersistent) return true;
    if (nativeTick <= 0 || nowTick < nativeTick) return false;
    return nowTick - nativeTick < transientWindow.count();
}

std::optional<std::array<std::uint8_t, 11>> AudioTriggerAssistState::updateSynthetic(
    TriggerSide side, std::int64_t nowTick, bool pressed, double level,
    unsigned gainPercent, std::chrono::nanoseconds transientWindow,
    std::chrono::nanoseconds updateInterval) noexcept {
    if (nativeActive(nowTick, transientWindow)) {
        // Native feedback wins; drop the synthetic latch without writing.
        ownActive = false;
        lastEffect = {};
        return std::nullopt;
    }

    if (!pressed || !(level > 0.0) || !std::isfinite(level) || gainPercent == 0) {
        if (!ownActive) return std::nullopt;
        ownActive = false;
        lastEffect = {};
        lastSentTick = nowTick;
        return makeNormalAudioTriggerEffect();
    }

    const auto effect = makeAudioTriggerEffect(side, level, gainPercent);
    if (effect[0] == kAudioTriggerNormalType) {
        if (!ownActive) return std::nullopt;
        ownActive = false;
        lastEffect = {};
        lastSentTick = nowTick;
        return effect;
    }

    if (!ownActive) {
        ownActive = true;
        lastEffect = effect;
        lastSentTick = nowTick;
        return effect;
    }
    if (effect == lastEffect) return std::nullopt;
    if (nowTick >= lastSentTick && nowTick - lastSentTick < updateInterval.count()) {
        return std::nullopt;
    }
    ownActive = true;
    lastEffect = effect;
    lastSentTick = nowTick;
    return effect;
}

std::optional<std::array<std::uint8_t, 11>> AudioTriggerAssistState::clear() noexcept {
    const bool wasActive = ownActive;
    nativeOwns = false;
    nativePersistent = false;
    nativeType = 0;
    nativeEffect = {};
    nativeTick = 0;
    ownActive = false;
    lastEffect = {};
    lastSentTick = 0;
    if (!wasActive) return std::nullopt;
    return makeNormalAudioTriggerEffect();
}

bool hasNonZeroAudioGripActivity(
    const dualsense::DualSenseFeedback& feedback) noexcept {
    if (feedback.kind == dualsense::FeedbackKind::AudioHaptics) {
        // VIIPER can emit AudioHaptics with zero energy for silent audio; such
        // frames are not native activity and must not renew the priority
        // window.
        return feedback.leftEnergy != 0 || feedback.rightEnergy != 0 ||
               feedback.leftPeak != 0 || feedback.rightPeak != 0 ||
               feedback.leftTransient != 0 || feedback.rightTransient != 0;
    }
    if (feedback.kind == dualsense::FeedbackKind::HidOutput) {
        return feedback.requestsRumbleUpdate() &&
               (feedback.rumbleLeft != 0 || feedback.rumbleRight != 0);
    }
    return false;
}

void AudioGripAssistState::reset() noexcept {
    *this = AudioGripAssistState{};
}

bool AudioGripAssistState::observeNative(
    const dualsense::DualSenseFeedback& feedback, std::int64_t tick) noexcept {
    if (!hasNonZeroAudioGripActivity(feedback)) return false;
    lastNativeTick = tick;
    // Return true when a synthetic stream was latched so the caller can drop
    // the audio component immediately. updateAudioGripAssist() then reports
    // Preempt once to reset the synthetic bookkeeping.
    return syntheticActive;
}

bool AudioGripAssistState::nativeActive(
    std::int64_t nowTick, std::chrono::nanoseconds window) const noexcept {
    if (lastNativeTick <= 0 || nowTick < lastNativeTick) return false;
    return nowTick - lastNativeTick < window.count();
}

AudioGripAction updateAudioGripAssist(
    AudioGripAssistState& state, std::int64_t nowTick, bool captureActive,
    const AudioAssistLevels& levels, std::uint64_t sequence,
    std::chrono::nanoseconds priorityWindow) noexcept {
    if (state.nativeActive(nowTick, priorityWindow)) {
        if (state.syntheticActive) {
            state.syntheticActive = false;
            state.lastSequence = 0;
            return AudioGripAction::Preempt;
        }
        return AudioGripAction::None;
    }

    const bool hasSignal = captureActive && (levels.lowLevel > 0.0 || levels.highLevel > 0.0);
    if (hasSignal) {
        if (!state.syntheticActive || state.lastSequence != sequence) {
            state.syntheticActive = true;
            state.lastSequence = sequence;
            return AudioGripAction::Inject;
        }
        return AudioGripAction::None;
    }

    if (state.syntheticActive) {
        state.syntheticActive = false;
        state.lastSequence = sequence;
        return AudioGripAction::Release;
    }
    return AudioGripAction::None;
}

AudioAssistDsp::Biquad AudioAssistDsp::makeHighPass(double cutoff, double sampleRate) noexcept {
    Biquad filter;
    const double w0 = 2.0 * kPi * cutoff / sampleRate;
    const double cosW0 = std::cos(w0);
    const double sinW0 = std::sin(w0);
    const double alpha = sinW0 / (2.0 * kButterworthQ);
    const double a0 = 1.0 + alpha;
    filter.b0 = (1.0 + cosW0) * 0.5 / a0;
    filter.b1 = -(1.0 + cosW0) / a0;
    filter.b2 = (1.0 + cosW0) * 0.5 / a0;
    filter.a1 = (-2.0 * cosW0) / a0;
    filter.a2 = (1.0 - alpha) / a0;
    return filter;
}

AudioAssistDsp::Biquad AudioAssistDsp::makeLowPass(double cutoff, double sampleRate) noexcept {
    Biquad filter;
    const double w0 = 2.0 * kPi * cutoff / sampleRate;
    const double cosW0 = std::cos(w0);
    const double sinW0 = std::sin(w0);
    const double alpha = sinW0 / (2.0 * kButterworthQ);
    const double a0 = 1.0 + alpha;
    filter.b0 = (1.0 - cosW0) * 0.5 / a0;
    filter.b1 = (1.0 - cosW0) / a0;
    filter.b2 = (1.0 - cosW0) * 0.5 / a0;
    filter.a1 = (-2.0 * cosW0) / a0;
    filter.a2 = (1.0 - alpha) / a0;
    return filter;
}

void AudioAssistDsp::Biquad::reset() noexcept {
    z1 = 0.0;
    z2 = 0.0;
}

double AudioAssistDsp::Biquad::process(double input) noexcept {
    const double output = b0 * input + z1;
    z1 = b1 * input - a1 * output + z2;
    z2 = b2 * input - a2 * output;
    return output;
}

AudioAssistDsp::AudioAssistDsp(int sampleRate) noexcept {
    sampleRate_ = sampleRate > 0 ? static_cast<double>(sampleRate)
                                 : static_cast<double>(kAudioAssistSampleRate);
    configure();
    reset();
}

void AudioAssistDsp::configure() noexcept {
    const double dt = 1.0 / sampleRate_;
    attackCoefficient_ = 1.0 - std::exp(-dt / kAttackSeconds);
    releaseCoefficient_ = 1.0 - std::exp(-dt / kReleaseSeconds);
    slowFloorCoefficient_ = 1.0 - std::exp(-dt / kSlowFloorSeconds);
    lowBand_.highPass = makeHighPass(kLowBandLowHz, sampleRate_);
    lowBand_.lowPass = makeLowPass(kLowBandHighHz, sampleRate_);
    highBand_.highPass = makeHighPass(kHighBandLowHz, sampleRate_);
    highBand_.lowPass = makeLowPass(kHighBandHighHz, sampleRate_);
}

void AudioAssistDsp::reset() noexcept {
    const auto resetBand = [](Band& band) {
        band.highPass.reset();
        band.lowPass.reset();
        band.fastEnvelope = 0.0;
        band.slowFloor = kAudioAssistNoiseFloor;
        band.gateOpen = false;
        band.idleSeconds = 0.0;
        band.idleScale = 1.0;
        band.level = 0.0;
    };
    resetBand(lowBand_);
    resetBand(highBand_);
}

void AudioAssistDsp::processBand(Band& band, double sample, double dt) noexcept {
    double filtered = band.highPass.process(sample);
    filtered = band.lowPass.process(filtered);
    const double rectified = std::fabs(filtered);
    const double envelopeCoefficient =
        rectified > band.fastEnvelope ? attackCoefficient_ : releaseCoefficient_;
    band.fastEnvelope += (rectified - band.fastEnvelope) * envelopeCoefficient;

    if (!band.gateOpen || band.fastEnvelope < band.slowFloor) {
        const double floorTarget =
            std::clamp(band.fastEnvelope, kAudioAssistNoiseFloor, 1.0);
        band.slowFloor += (floorTarget - band.slowFloor) * slowFloorCoefficient_;
    }

    const double floor = (std::max)(band.slowFloor, kAudioAssistNoiseFloor);
    const double ratio = band.fastEnvelope / floor;
    band.gateOpen = nextAudioGateState(band.gateOpen, ratio);

    if (band.gateOpen) {
        // Gate reopened: keep the decayed level as the starting point and ramp
        // back to full strength with an explicit time constant. A single frame
        // above the noise floor must not snap the scale back to 1.0.
        band.idleSeconds = 0.0;
        if (band.idleScale < 1.0) {
            const double recovery =
                1.0 - std::exp(-dt / kAudioIdleRecoverySeconds);
            band.idleScale += (1.0 - band.idleScale) * recovery;
            if (band.idleScale > 1.0) band.idleScale = 1.0;
        }
    } else {
        // Gate closed: time keeps accumulating regardless of small residual
        // energy, so a long quiet stretch is not forgotten between frames.
        band.idleSeconds += dt;
        if (band.idleSeconds >= kAudioIdleThresholdSeconds) {
            const double decay =
                (dt / kAudioIdleDecaySeconds) * (1.0 - kAudioIdleDecayFloor);
            band.idleScale = (std::max)(kAudioIdleDecayFloor, band.idleScale - decay);
        }
    }

    band.idleScale = std::clamp(band.idleScale, kAudioIdleDecayFloor, 1.0);
    if (!band.gateOpen) {
        band.level = 0.0;
        return;
    }
    const double excess = (std::max)(0.0, band.fastEnvelope - floor);
    band.level =
        std::clamp(excess * kAudioAssistSensitivity, 0.0, 1.0) * band.idleScale;
}

void AudioAssistDsp::processSample(double mono) noexcept {
    if (!std::isfinite(mono)) mono = 0.0;
    mono = std::clamp(mono, -1.0, 1.0);
    const double dt = 1.0 / sampleRate_;
    processBand(lowBand_, mono, dt);
    processBand(highBand_, mono, dt);
}

void AudioAssistDsp::processStereo(
    const std::int16_t* interleavedStereo, std::size_t frames) noexcept {
    if (!interleavedStereo || frames == 0) return;
    for (std::size_t index = 0; index < frames; ++index) {
        const double left = static_cast<double>(interleavedStereo[index * 2]);
        const double right = static_cast<double>(interleavedStereo[index * 2 + 1]);
        processSample((left + right) * (0.5 / 32768.0));
    }
}

void AudioAssistDsp::processSilence(std::size_t frames) noexcept {
    const double dt = 1.0 / sampleRate_;
    for (std::size_t index = 0; index < frames; ++index) {
        processBand(lowBand_, 0.0, dt);
        processBand(highBand_, 0.0, dt);
    }
}

AudioAssistLevels AudioAssistDsp::levels() const noexcept {
    return {lowBand_.level, highBand_.level};
}

bool AudioAssistDsp::lowGateOpen() const noexcept {
    return lowBand_.gateOpen;
}

bool AudioAssistDsp::highGateOpen() const noexcept {
    return highBand_.gateOpen;
}

double AudioAssistDsp::lowIdleScale() const noexcept {
    return lowBand_.idleScale;
}

double AudioAssistDsp::highIdleScale() const noexcept {
    return highBand_.idleScale;
}

#ifdef _WIN32
namespace {

constexpr GUID kIIDIAgileObjectLocal =
    {0x94EA2B94, 0xE9CC, 0x49E0, {0xC0, 0xFF, 0xEE, 0x64, 0xCA, 0x8F, 0x5B, 0x90}};

class AudioActivationHandler final : public IActivateAudioInterfaceCompletionHandler {
public:
    AudioActivationHandler() noexcept {
        event_ = CreateEventW(nullptr, TRUE, FALSE, nullptr);
    }

    ~AudioActivationHandler() {
        if (event_) CloseHandle(event_);
        if (client_) client_->Release();
    }

    AudioActivationHandler(const AudioActivationHandler&) = delete;
    AudioActivationHandler& operator=(const AudioActivationHandler&) = delete;

    HRESULT STDMETHODCALLTYPE QueryInterface(REFIID riid, void** ppv) override {
        if (!ppv) return E_POINTER;
        *ppv = nullptr;
        if (IsEqualIID(riid, IID_IUnknown) ||
            IsEqualIID(riid, __uuidof(IActivateAudioInterfaceCompletionHandler))) {
            *ppv = static_cast<IActivateAudioInterfaceCompletionHandler*>(this);
        } else if (IsEqualIID(riid, kIIDIAgileObjectLocal)) {
            *ppv = static_cast<IUnknown*>(
                static_cast<IActivateAudioInterfaceCompletionHandler*>(this));
        } else {
            return E_NOINTERFACE;
        }
        AddRef();
        return S_OK;
    }

    ULONG STDMETHODCALLTYPE AddRef() override {
        return static_cast<ULONG>(refs_.fetch_add(1, std::memory_order_relaxed) + 1);
    }

    ULONG STDMETHODCALLTYPE Release() override {
        const LONG remaining = refs_.fetch_sub(1, std::memory_order_relaxed) - 1;
        if (remaining == 0) delete this;
        return static_cast<ULONG>(remaining);
    }

    HRESULT STDMETHODCALLTYPE ActivateCompleted(
        IActivateAudioInterfaceAsyncOperation* operation) override {
        HRESULT activationResult = E_FAIL;
        IUnknown* unknown = nullptr;
        const HRESULT result = operation
            ? operation->GetActivateResult(&activationResult, &unknown)
            : E_POINTER;
        if (SUCCEEDED(result) && SUCCEEDED(activationResult) && unknown) {
            result_ = unknown->QueryInterface(
                __uuidof(IAudioClient), reinterpret_cast<void**>(&client_));
            if (FAILED(result_)) result_ = activationResult;
            unknown->Release();
        } else {
            result_ = FAILED(result) ? result : activationResult;
        }
        if (event_) SetEvent(event_);
        return S_OK;
    }

    HANDLE event() const noexcept { return event_; }
    HRESULT result() const noexcept { return result_; }
    IAudioClient* takeClient() noexcept {
        IAudioClient* client = client_;
        client_ = nullptr;
        return client;
    }

private:
    std::atomic<LONG> refs_{1};
    HANDLE event_ = nullptr;
    HRESULT result_ = E_FAIL;
    IAudioClient* client_ = nullptr;
};

struct ProcessCapture {
    IAudioClient* client = nullptr;
    IAudioCaptureClient* capture = nullptr;
    HANDLE sampleEvent = nullptr;

    ProcessCapture() = default;
    ProcessCapture(const ProcessCapture&) = delete;
    ProcessCapture& operator=(const ProcessCapture&) = delete;
    ProcessCapture(ProcessCapture&& other) noexcept
        : client(other.client), capture(other.capture), sampleEvent(other.sampleEvent) {
        other.client = nullptr;
        other.capture = nullptr;
        other.sampleEvent = nullptr;
    }
    ProcessCapture& operator=(ProcessCapture&& other) noexcept {
        if (this == &other) return *this;
        release();
        client = other.client;
        capture = other.capture;
        sampleEvent = other.sampleEvent;
        other.client = nullptr;
        other.capture = nullptr;
        other.sampleEvent = nullptr;
        return *this;
    }

    [[nodiscard]] bool active() const noexcept {
        return client && capture && sampleEvent;
    }

    void release() noexcept {
        if (client) (void)client->Stop();
        if (capture) {
            capture->Release();
            capture = nullptr;
        }
        if (sampleEvent) {
            CloseHandle(sampleEvent);
            sampleEvent = nullptr;
        }
        if (client) {
            client->Release();
            client = nullptr;
        }
    }

    ~ProcessCapture() { release(); }
};

std::wstring queryProcessName(std::uint32_t processId) {
    std::wstring name;
    const HANDLE snapshot = CreateToolhelp32Snapshot(TH32CS_SNAPPROCESS, 0);
    if (snapshot == INVALID_HANDLE_VALUE) return name;
    PROCESSENTRY32W entry{};
    entry.dwSize = sizeof(entry);
    for (BOOL found = Process32FirstW(snapshot, &entry); found;
         found = Process32NextW(snapshot, &entry)) {
        if (entry.th32ProcessID == processId) {
            name.assign(entry.szExeFile);
            break;
        }
    }
    CloseHandle(snapshot);
    return name;
}

std::uint32_t foregroundProcessId() noexcept {
    const HWND foreground = GetForegroundWindow();
    if (!foreground) return 0;
    DWORD processId = 0;
    GetWindowThreadProcessId(foreground, &processId);
    return static_cast<std::uint32_t>(processId);
}

std::string formatHresult(HRESULT hr) {
    char buffer[16]{};
    std::snprintf(buffer, sizeof(buffer), "%08X", static_cast<unsigned>(hr));
    return buffer;
}

HRESULT drainCapture(ProcessCapture& capture, AudioAssistDsp& dsp,
                     std::uint64_t& capturedFrames, std::uint64_t& blocks,
                     bool& gotData) noexcept {
    gotData = false;
    for (;;) {
        UINT32 packetFrames = 0;
        HRESULT hr = capture.capture->GetNextPacketSize(&packetFrames);
        if (FAILED(hr)) return hr;
        if (packetFrames == 0) return S_OK;

        BYTE* data = nullptr;
        UINT32 frames = 0;
        DWORD flags = 0;
        UINT64 devicePosition = 0;
        UINT64 qpcPosition = 0;
        hr = capture.capture->GetBuffer(
            &data, &frames, &flags, &devicePosition, &qpcPosition);
        if (FAILED(hr)) return hr;

        if (frames > 0) {
            gotData = true;
            if ((flags & AUDCLNT_BUFFERFLAGS_SILENT) != 0 || !data) {
                dsp.processSilence(frames);
            } else {
                dsp.processStereo(reinterpret_cast<const std::int16_t*>(data), frames);
            }
            capturedFrames += frames;
            ++blocks;
        }
        hr = capture.capture->ReleaseBuffer(frames);
        if (FAILED(hr)) return hr;
    }
}

} // namespace

struct AudioAssist::Impl {
    explicit Impl(AudioAssistOptions options) : options_(options) {}
    ~Impl() { stop(); }

    AudioAssistOptions options_;
    std::atomic_bool stop_{false};
    std::atomic_bool running_{false};
    std::thread worker_;
    mutable std::mutex snapshotMutex_;
    AudioAssistSnapshot snapshot_{};
    mutable std::mutex statsMutex_;
    std::string targetProcessName_;
    std::string lastError_;
    std::uint32_t lastErrorHresult_ = 0;
    std::atomic_uint64_t foregroundChanges_{0};
    std::atomic_uint64_t ignoredForegroundChanges_{0};
    std::atomic_uint64_t captureRestarts_{0};
    std::atomic_uint64_t captureFailures_{0};
    std::atomic_uint64_t capturedFrames_{0};
    std::atomic_uint64_t blocks_{0};

    void publish(const AudioAssistLevels& levels, std::uint32_t processId,
                 bool captureActive) noexcept {
        std::lock_guard lock(snapshotMutex_);
        snapshot_.levels = levels;
        snapshot_.targetProcessId = processId;
        snapshot_.captureActive = captureActive;
        ++snapshot_.sequence;
    }

    void updateTarget(std::uint32_t processId, const std::wstring& name) {
        std::string converted;
        if (processId != 0 && !name.empty()) {
            converted.reserve(name.size());
            for (const wchar_t character : name) {
                const unsigned code = static_cast<unsigned>(character);
                converted.push_back(code <= 0x7FU
                    ? static_cast<char>(code)
                    : '?');
            }
        }
        std::lock_guard lock(statsMutex_);
        targetProcessName_ = std::move(converted);
    }

    void recordFailure(HRESULT hr, const std::string& message) {
        captureFailures_.fetch_add(1, std::memory_order_relaxed);
        bool shouldLog = false;
        {
            std::lock_guard lock(statsMutex_);
            lastErrorHresult_ = static_cast<std::uint32_t>(hr);
            if (message != lastError_) {
                lastError_ = message;
                shouldLog = true;
            }
        }
        if (shouldLog) {
            std::fprintf(stderr, "[audio-assist] %s (hr=0x%s)\n",
                         message.c_str(), formatHresult(hr).c_str());
            std::fflush(stderr);
        }
    }

    HRESULT activateProcess(std::uint32_t processId, IAudioClient** client,
                            bool& aborted) noexcept {
        *client = nullptr;
        aborted = false;
        AudioActivationHandler* handler = new (std::nothrow) AudioActivationHandler();
        if (!handler) return E_OUTOFMEMORY;
        if (!handler->event()) {
            const HRESULT hr = HRESULT_FROM_WIN32(GetLastError());
            handler->Release();
            return hr;
        }

        AUDIOCLIENT_ACTIVATION_PARAMS parameters{};
        parameters.ActivationType = AUDIOCLIENT_ACTIVATION_TYPE_PROCESS_LOOPBACK;
        parameters.ProcessLoopbackParams.TargetProcessId = processId;
        parameters.ProcessLoopbackParams.ProcessLoopbackMode =
            PROCESS_LOOPBACK_MODE_INCLUDE_TARGET_PROCESS_TREE;

        PROPVARIANT variant{};
        variant.vt = VT_BLOB;
        variant.blob.cbSize = sizeof(parameters);
        variant.blob.pBlobData = reinterpret_cast<BYTE*>(&parameters);

        IActivateAudioInterfaceAsyncOperation* operation = nullptr;
        HRESULT hr = ActivateAudioInterfaceAsync(
            VIRTUAL_AUDIO_DEVICE_PROCESS_LOOPBACK, __uuidof(IAudioClient),
            &variant, handler, &operation);
        if (SUCCEEDED(hr)) {
            hr = E_PENDING;
            for (;;) {
                if (stop_.load(std::memory_order_relaxed)) {
                    aborted = true;
                    hr = E_ABORT;
                    break;
                }
                const DWORD wait = WaitForSingleObject(handler->event(), 20);
                if (wait == WAIT_OBJECT_0) {
                    hr = handler->result();
                    break;
                }
                if (wait != WAIT_TIMEOUT) {
                    hr = HRESULT_FROM_WIN32(GetLastError());
                    break;
                }
                if (foregroundProcessId() != processId) {
                    aborted = true;
                    hr = E_ABORT;
                    break;
                }
            }
            if (!aborted && SUCCEEDED(hr)) {
                IAudioClient* activated = handler->takeClient();
                if (activated) {
                    *client = activated;
                } else {
                    hr = E_NOINTERFACE;
                }
            }
        }
        if (operation) operation->Release();
        handler->Release();
        return hr;
    }

    HRESULT openCapture(std::uint32_t processId, ProcessCapture& capture,
                        bool& aborted) noexcept {
        aborted = false;
        ProcessCapture opened;
        IAudioClient* client = nullptr;
        HRESULT hr = activateProcess(processId, &client, aborted);
        if (FAILED(hr) || !client) {
            if (client) client->Release();
            return FAILED(hr) ? hr : E_FAIL;
        }

        WAVEFORMATEX format{};
        format.wFormatTag = WAVE_FORMAT_PCM;
        format.nChannels = 2;
        format.nSamplesPerSec = static_cast<DWORD>(kAudioAssistSampleRate);
        format.wBitsPerSample = 16;
        format.nBlockAlign = static_cast<WORD>(format.nChannels * format.wBitsPerSample / 8);
        format.nAvgBytesPerSec = format.nSamplesPerSec * format.nBlockAlign;
        hr = client->Initialize(
            AUDCLNT_SHAREMODE_SHARED,
            AUDCLNT_STREAMFLAGS_LOOPBACK | AUDCLNT_STREAMFLAGS_EVENTCALLBACK |
                AUDCLNT_STREAMFLAGS_AUTOCONVERTPCM |
                AUDCLNT_STREAMFLAGS_SRC_DEFAULT_QUALITY,
            0, 0, &format, nullptr);
        if (FAILED(hr)) {
            client->Release();
            return hr;
        }

        HANDLE sampleEvent = CreateEventW(nullptr, FALSE, FALSE, nullptr);
        if (!sampleEvent) {
            hr = HRESULT_FROM_WIN32(GetLastError());
            client->Release();
            return hr;
        }

        IAudioCaptureClient* captureClient = nullptr;
        hr = client->SetEventHandle(sampleEvent);
        if (SUCCEEDED(hr)) {
            hr = client->GetService(IID_PPV_ARGS(&captureClient));
        }
        if (SUCCEEDED(hr)) {
            hr = client->Start();
        }
        if (FAILED(hr)) {
            if (captureClient) captureClient->Release();
            CloseHandle(sampleEvent);
            if (client) client->Release();
            return hr;
        }
        opened.client = client;
        opened.capture = captureClient;
        opened.sampleEvent = sampleEvent;
        capture = std::move(opened);
        return S_OK;
    }

    void workerMain() {
        const HRESULT comResult = CoInitializeEx(nullptr, COINIT_MULTITHREADED);
        const bool comInitialized = SUCCEEDED(comResult);
        ProcessCapture capture;
        AudioAssistDsp dsp;
        std::uint32_t activeTarget = 0;
        std::uint32_t observedForegroundPid = 0;
        bool observedForegroundKnown = false;
        bool foregroundIsTarget = false;
        std::wstring foregroundName;
        std::uint32_t failedPid = 0;
        std::chrono::steady_clock::time_point nextRetry{};
        unsigned retryAttempt = 0;
        auto lastDspAt = std::chrono::steady_clock::now();

        const auto publishZero = [&]() {
            publish(AudioAssistLevels{}, 0, false);
        };
        const auto clearCapture = [&]() {
            capture.release();
            dsp.reset();
        };

        while (!stop_.load(std::memory_order_relaxed)) {
            const std::uint32_t currentForegroundPid = foregroundProcessId();
            if (!observedForegroundKnown || currentForegroundPid != observedForegroundPid) {
                observedForegroundKnown = true;
                observedForegroundPid = currentForegroundPid;
                foregroundName.clear();
                foregroundIsTarget = false;
                if (currentForegroundPid != 0 &&
                    currentForegroundPid != GetCurrentProcessId()) {
                    foregroundName = queryProcessName(currentForegroundPid);
                    if (!foregroundName.empty() &&
                        !isIgnoredAudioAssistProcessName(foregroundName)) {
                        foregroundIsTarget = true;
                    }
                }
                if (foregroundIsTarget) {
                    foregroundChanges_.fetch_add(1, std::memory_order_relaxed);
                } else {
                    ignoredForegroundChanges_.fetch_add(1, std::memory_order_relaxed);
                }
            }

            const std::uint32_t desiredPid =
                foregroundIsTarget ? observedForegroundPid : 0;
            if (desiredPid != activeTarget) {
                if (activeTarget != 0 || capture.active()) {
                    publishZero();
                }
                clearCapture();
                activeTarget = desiredPid;
                updateTarget(activeTarget, activeTarget != 0 ? foregroundName : std::wstring{});
                failedPid = 0;
                retryAttempt = 0;
                nextRetry = {};
            }

            if (activeTarget == 0) {
                if (capture.active()) {
                    publishZero();
                    clearCapture();
                }
                std::this_thread::sleep_for(std::chrono::milliseconds(20));
                continue;
            }

            if (!capture.active()) {
                const auto now = std::chrono::steady_clock::now();
                if (failedPid != activeTarget || now >= nextRetry) {
                    ProcessCapture opened;
                    bool aborted = false;
                    const HRESULT hr = openCapture(activeTarget, opened, aborted);
                    if (SUCCEEDED(hr) && opened.active()) {
                        capture = std::move(opened);
                        lastDspAt = std::chrono::steady_clock::now();
                        captureRestarts_.fetch_add(1, std::memory_order_relaxed);
                        failedPid = 0;
                        retryAttempt = 0;
                        nextRetry = {};
                        publish(dsp.levels(), activeTarget, true);
                    } else if (!aborted) {
                        failedPid = activeTarget;
                        ++retryAttempt;
                        const unsigned shift = (std::min)(retryAttempt - 1U, 3U);
                        const unsigned delayMs = (std::min)(4000U, 500U << shift);
                        nextRetry = std::chrono::steady_clock::now() +
                                    std::chrono::milliseconds(delayMs);
                        const HRESULT failure = FAILED(hr) ? hr : E_FAIL;
                        recordFailure(failure,
                            "process loopback capture failed for pid " +
                            std::to_string(activeTarget) + " (hr=0x" +
                            formatHresult(failure) + ")");
                        publish(AudioAssistLevels{}, activeTarget, false);
                    }
                }
                if (!capture.active()) {
                    std::this_thread::sleep_for(std::chrono::milliseconds(20));
                    continue;
                }
            }

            const DWORD wait = WaitForSingleObject(capture.sampleEvent, 20);
            if (wait == WAIT_FAILED) {
                const HRESULT hr = HRESULT_FROM_WIN32(GetLastError());
                recordFailure(hr, "process loopback wait failed");
                publish(AudioAssistLevels{}, activeTarget, false);
                clearCapture();
                failedPid = activeTarget;
                ++retryAttempt;
                nextRetry = std::chrono::steady_clock::now() +
                            std::chrono::milliseconds(500);
                continue;
            }

            bool gotData = false;
            HRESULT drainResult = S_OK;
            std::uint64_t packetFrames = 0;
            std::uint64_t blockCount = 0;
            if (wait == WAIT_OBJECT_0) {
                drainResult = drainCapture(
                    capture, dsp, packetFrames, blockCount, gotData);
            }
            const auto now = std::chrono::steady_clock::now();
            if (FAILED(drainResult)) {
                recordFailure(drainResult, "process loopback capture read failed");
                publish(AudioAssistLevels{}, activeTarget, false);
                clearCapture();
                failedPid = activeTarget;
                ++retryAttempt;
                nextRetry = std::chrono::steady_clock::now() +
                            std::chrono::milliseconds(500);
                continue;
            }
            if (packetFrames > 0) {
                capturedFrames_.fetch_add(packetFrames, std::memory_order_relaxed);
            }
            if (!gotData) {
                double elapsed = std::chrono::duration<double>(now - lastDspAt).count();
                elapsed = std::clamp(elapsed, 0.0, 0.25);
                if (elapsed > 0.0) {
                    const auto frames = static_cast<std::size_t>(
                        elapsed * static_cast<double>(kAudioAssistSampleRate) + 0.5);
                    if (frames > 0) {
                        dsp.processSilence(frames);
                        ++blockCount;
                    }
                }
            }
            if (blockCount > 0) {
                blocks_.fetch_add(blockCount, std::memory_order_relaxed);
            }
            lastDspAt = now;
            publish(dsp.levels(), activeTarget, true);
        }

        capture.release();
        dsp.reset();
        publish(AudioAssistLevels{}, 0, false);
        if (comInitialized) CoUninitialize();
    }

    bool start() {
        if (running_.load(std::memory_order_acquire)) return true;
        if (worker_.joinable()) worker_.join();
        stop_.store(false, std::memory_order_release);
        try {
            worker_ = std::thread([this] {
                try {
                    workerMain();
                } catch (...) {
                    publish(AudioAssistLevels{}, 0, false);
                    recordFailure(E_FAIL, "audio assist worker stopped after an exception");
                }
                running_.store(false, std::memory_order_release);
            });
        } catch (...) {
            recordFailure(E_FAIL, "could not create audio assist worker thread");
            running_.store(false, std::memory_order_release);
            return false;
        }
        running_.store(true, std::memory_order_release);
        return true;
    }

    void stop() {
        stop_.store(true, std::memory_order_release);
        if (worker_.joinable()) worker_.join();
        running_.store(false, std::memory_order_release);
    }

    AudioAssistSnapshot poll() const {
        std::lock_guard lock(snapshotMutex_);
        return snapshot_;
    }

    AudioAssistStats stats() const {
        AudioAssistStats result{};
        {
            std::lock_guard lock(snapshotMutex_);
            result.sequence = snapshot_.sequence;
            result.targetProcessId = snapshot_.targetProcessId;
            result.captureActive = snapshot_.captureActive;
        }
        {
            std::lock_guard lock(statsMutex_);
            result.targetProcessName = targetProcessName_;
            result.lastError = lastError_;
            result.lastErrorHresult = lastErrorHresult_;
        }
        result.foregroundChanges = foregroundChanges_.load(std::memory_order_relaxed);
        result.ignoredForegroundChanges =
            ignoredForegroundChanges_.load(std::memory_order_relaxed);
        result.captureRestarts = captureRestarts_.load(std::memory_order_relaxed);
        result.captureFailures = captureFailures_.load(std::memory_order_relaxed);
        result.capturedFrames = capturedFrames_.load(std::memory_order_relaxed);
        result.blocks = blocks_.load(std::memory_order_relaxed);
        result.running = running_.load(std::memory_order_acquire);
        return result;
    }
};

#else

struct AudioAssist::Impl {
    explicit Impl(AudioAssistOptions options) : options_(options) {}
    AudioAssistOptions options_;
    mutable std::mutex mutex_;
    AudioAssistSnapshot snapshot_{};
    std::string error_;

    bool start() {
        std::lock_guard lock(mutex_);
        error_ = "audio assist process loopback is only available on Windows";
        return false;
    }
    void stop() {}
    AudioAssistSnapshot poll() const {
        std::lock_guard lock(mutex_);
        return snapshot_;
    }
    AudioAssistStats stats() const {
        AudioAssistStats result{};
        std::lock_guard lock(mutex_);
        result.sequence = snapshot_.sequence;
        result.targetProcessId = snapshot_.targetProcessId;
        result.captureActive = snapshot_.captureActive;
        result.lastError = error_;
        return result;
    }
};

#endif

AudioAssist::AudioAssist(AudioAssistOptions options)
    : impl_(std::make_unique<Impl>(options)) {}

AudioAssist::~AudioAssist() = default;

bool AudioAssist::start() {
    return impl_ && impl_->start();
}

void AudioAssist::stop() {
    if (impl_) impl_->stop();
}

bool AudioAssist::running() const noexcept {
#ifdef _WIN32
    return impl_ && impl_->running_.load(std::memory_order_acquire);
#else
    return false;
#endif
}

AudioAssistSnapshot AudioAssist::poll() const {
    return impl_ ? impl_->poll() : AudioAssistSnapshot{};
}

AudioAssistStats AudioAssist::stats() const {
    return impl_ ? impl_->stats() : AudioAssistStats{};
}

} // namespace asb::audio
