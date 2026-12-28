#include "cli/Commands.h"
#include "cli/CommandSupport.h"
#include "cli/DeviceOpenRetry.h"
#include "flydigi/Apex5Device.h"
#include "platform/RunningProcesses.h"
#include "platform/SessionControl.h"
#include "platform/SpaceStationProcesses.h"
#include "telemetry/ForzaTelemetry.h"
#include "telemetry/ForzaTelemetryRules.h"
#include "telemetry/ForzaUdpReceiver.h"

#include <algorithm>
#include <chrono>
#include <cstdint>
#include <iostream>
#include <memory>
#include <optional>
#include <string>
#include <string_view>
#include <utility>
#include <vector>

namespace asb::cli {
namespace {

struct ControllerCleanupResult {
    bool triggersOk = true;
    std::string triggerError;
    bool rumbleOk = true;
    std::string rumbleError;
};

} // namespace

int commandForzaTelemetry(int argc, char** argv) {
    g_stopRequested.store(false, std::memory_order_relaxed);
    asb::telemetry::ForzaTelemetryConfig config{};
    std::string error;
    if (!asb::telemetry::parseForzaTelemetryArguments(argc, argv, config, error)) {
        std::cerr << error << '\n' << asb::telemetry::forzaTelemetryUsage();
        return 1;
    }

    auto globalSessionStop = asb::platform::createGlobalSessionStop(error);
    if (!globalSessionStop) {
        std::cerr << "Forza telemetry session ownership failed: " << error << '\n';
        return 13;
    }

    std::unique_ptr<asb::platform::SessionControl> sessionControl;
    if (!config.sessionToken.empty()) {
        sessionControl = asb::platform::connectSessionControl(
            config.sessionToken, config.sessionOwnerPid, error);
        if (!sessionControl) {
            std::cerr << "Forza telemetry session IPC connection failed: " << error << '\n';
            return 13;
        }
        if (!sessionControl->publish(asb::platform::SessionPhase::Starting, 0,
                                     "Forza telemetry initialization started.", error)) {
            std::string ignored;
            (void)sessionControl->signalReady(ignored);
            std::cerr << "Forza telemetry session status initialization failed: "
                      << error << '\n';
            return 13;
        }
    }

    const auto failSession = [&sessionControl](int exitCode, std::string_view message) {
        if (sessionControl) {
            std::string ignored;
            (void)sessionControl->publish(asb::platform::SessionPhase::Failed,
                                          exitCode, message, ignored);
            // Ready doubles as initialization-complete: on failure it wakes
            // the caller so it can read the status immediately.
            (void)sessionControl->signalReady(ignored);
        }
        return exitCode;
    };
    const auto stopRequested = [&]() {
        return g_stopRequested.load(std::memory_order_relaxed) ||
               globalSessionStop->stopRequested() ||
               (sessionControl && sessionControl->stopRequested());
    };
    const auto cancelStartup = [&]() {
        const std::string message =
            "Forza telemetry startup was cancelled by a stop request.";
        std::cout << message << '\n';
        return failSession(0, message);
    };

    const auto spaceStation = asb::platform::findSpaceStationProcesses(
        asb::platform::runningExecutableNames());
    if (!spaceStation.empty()) {
        const auto warning = asb::platform::spaceStationProcessWarning(spaceStation);
        std::cout << warning << '\n';
        std::cerr << warning << '\n';
    }

    std::optional<asb::flydigi::Apex5Device> device;
    asb::cli::CandidateSelection candidateSelection{};
    (void)asb::cli::retryDeviceOpen(
        asb::cli::DeviceOpenRetryPolicy{},
        [&](asb::cli::DeviceOpenFailure& failure) {
            error.clear();
            device = config.deviceIndex
                ? asb::cli::openSelectedIndex(config.deviceIndex, stopRequested,
                                              error, failure)
                : asb::cli::openFirstVerifiedCandidate(stopRequested, error,
                                                       failure, candidateSelection);
            return device.has_value();
        },
        stopRequested);
    if (!device) {
        if (stopRequested()) return cancelStartup();
        const std::string message = "APEX identity check failed: " + error;
        std::cerr << message << '\n';
        return failSession(2, message);
    }
    if (candidateSelection.candidates > 1) {
        std::cout << asb::cli::describeCandidateSelection(candidateSelection, *device)
                  << std::endl;
    }
    if (!device->identity() || !device->identity()->supportsAdaptiveTriggers()) {
        const std::string message =
            "forza-telemetry requires a verified Apex 4 or Apex 5 controller "
            "with adaptive triggers.";
        std::cerr << message << '\n';
        return failSession(3, message);
    }
    if (sessionControl) {
        sessionControl->markProgress(asb::platform::SessionProgress::ControllerVerified);
    }
    if (stopRequested()) return cancelStartup();

    auto receiver = asb::telemetry::createForzaUdpReceiver();
    if (!receiver) {
        const std::string message =
            "Forza telemetry UDP receiver is not available on this platform.";
        std::cerr << message << '\n';
        return failSession(6, message);
    }
    if (!receiver->bind(config.port, error)) {
        const std::string message =
            "Forza telemetry UDP bind failed on 127.0.0.1:" +
            std::to_string(config.port) + ": " + error;
        std::cerr << message << '\n';
        return failSession(6, message);
    }

    if (!device->clearAll(error)) {
        const std::string message =
            "Could not establish a Normal trigger baseline: " + error;
        std::cerr << message << '\n';
        return failSession(5, message);
    }
    if (!device->stopRumble(error)) {
        const std::string message =
            "Could not establish a stopped grip-rumble baseline: " + error;
        std::string ignored;
        (void)device->clearAll(ignored);
        std::cerr << message << '\n';
        return failSession(12, message);
    }

    const auto cleanupController = [&]() -> ControllerCleanupResult {
        ControllerCleanupResult result{};
        device->stopAsyncWrites();
        result.triggersOk = device->clearAll(result.triggerError);
        result.rumbleOk = device->stopRumble(result.rumbleError);
        return result;
    };

    if (stopRequested()) {
        (void)cleanupController();
        return cancelStartup();
    }

    if (!device->startAsyncWrites(error)) {
        const std::string message =
            "Could not start the APEX feedback writer: " + error;
        (void)cleanupController();
        std::cerr << message << '\n';
        return failSession(4, message);
    }

    if (sessionControl) {
        const std::string readyMessage =
            "ASB_READY|" + device->identity()->describe();
        const bool published = sessionControl->publish(
            asb::platform::SessionPhase::Ready, 0, readyMessage, error);
        if (published) {
            sessionControl->markProgress(
                asb::platform::SessionProgress::RuntimeReady);
        }
        if (!published || !sessionControl->signalReady(error)) {
            const std::string signalError = error;
            const auto cleanup = cleanupController();
            (void)cleanup;
            const std::string message =
                "Forza telemetry session ready signal failed: " + signalError;
            std::cerr << message << '\n';
            return failSession(13, message);
        }
    }

    asb::telemetry::ForzaRuleConfig ruleConfig{};
    ruleConfig.telemetryTimeoutMs = config.telemetryTimeoutMs;
    ruleConfig.redlinePercent = config.redlinePercent;
    ruleConfig.redlineReleasePercent = config.redlineReleasePercent;
    ruleConfig.redlineStrength = config.redlineStrength;
    ruleConfig.redlineFrequency = config.redlineFrequency;
    ruleConfig.shiftMs = config.shiftMs;
    ruleConfig.slipThreshold = config.slipThreshold;
    ruleConfig.slipFull = config.slipFull;
    ruleConfig.grip = config.grip;
    ruleConfig.gripMax = config.gripMax;
    ruleConfig.topGear = config.topGear;
    asb::telemetry::ForzaTelemetryRules rules(ruleConfig);
    asb::telemetry::ForzaTelemetryRuntimeStats stats{};

    std::cout << asb::telemetry::formatForzaTelemetryStartup(config)
              << "APEX verified: " << device->identity()->describe() << '\n'
              << "Forza telemetry routing enabled (triggers 0x51, grip 0x12).\n"
              << (config.seconds > 0
                      ? "Forza telemetry running for " +
                            std::to_string(config.seconds) + " seconds...\n"
                      : "Forza telemetry running; press Ctrl+C to stop cleanly.\n");

    const auto applyOutput = [&](const asb::telemetry::ForzaRuleOutput& output) -> bool {
        if (output.leftTrigger) {
            if (!device->queueTriggerRaw(*output.leftTrigger, error)) return false;
            ++stats.triggerWrites;
        }
        if (output.rightTrigger) {
            if (!device->queueTriggerRaw(*output.rightTrigger, error)) return false;
            ++stats.triggerWrites;
        }
        if (output.rumble) {
            if (!device->queueRumble(output.rumble->first, output.rumble->second,
                                     error)) {
                return false;
            }
            ++stats.rumbleWrites;
        }
        return true;
    };

    const auto startedAt = std::chrono::steady_clock::now();
    const std::optional<std::chrono::steady_clock::time_point> deadline =
        config.seconds > 0
            ? std::optional<std::chrono::steady_clock::time_point>(
                  startedAt + std::chrono::seconds(config.seconds))
            : std::nullopt;

    int exitCode = 0;
    std::string exitMessage;
    std::vector<std::uint8_t> datagram;

    while (!stopRequested()) {
        const auto now = std::chrono::steady_clock::now();
        if (deadline && now >= *deadline) break;

        auto wait = std::chrono::milliseconds(50);
        if (deadline) {
            const auto remaining = std::chrono::duration_cast<std::chrono::milliseconds>(
                *deadline - now);
            if (remaining.count() <= 0) break;
            if (remaining < wait) wait = remaining;
        }

        error.clear();
        const bool gotDatagram = receiver->receive(datagram, wait, error);
        if (!error.empty()) {
            exitCode = 6;
            exitMessage = "Forza telemetry UDP receive failed: " + error;
            break;
        }

        const auto loopNow = std::chrono::steady_clock::now();
        const auto nowMs = std::chrono::duration_cast<std::chrono::milliseconds>(
            loopNow - startedAt).count();

        asb::telemetry::ForzaRuleOutput output{};
        bool updated = false;
        if (gotDatagram) {
            ++stats.packets;
            const auto parsed = asb::telemetry::parseForzaDashPacket(datagram);
            if (!parsed) {
                ++stats.invalidPackets;
            } else {
                ++stats.validPackets;
                output = rules.update(*parsed, nowMs);
                updated = true;
            }
        }
        if (!updated) {
            output = rules.poll(nowMs);
        }

        if (!output.empty()) {
            if (!applyOutput(output)) {
                exitCode = 4;
                exitMessage = "Forza telemetry APEX trigger/rumble write failed: " +
                              error;
                break;
            }
        }

        std::string asyncError;
        if (device->takeAsyncWriteError(asyncError)) {
            exitCode = 4;
            exitMessage =
                "Forza telemetry stopped after an APEX feedback write failure: " +
                asyncError;
            break;
        }
    }

    if (sessionControl) {
        std::string ignored;
        (void)sessionControl->publish(asb::platform::SessionPhase::Stopping, 0,
                                      "Forza telemetry cleanup in progress.", ignored);
    }
    receiver->close();
    const auto cleanup = cleanupController();
    if (!cleanup.triggersOk) {
        std::cerr << "WARNING: automatic trigger reset failed: "
                  << cleanup.triggerError << '\n';
    }
    if (!cleanup.rumbleOk) {
        std::cerr << "WARNING: automatic grip-rumble stop failed: "
                  << cleanup.rumbleError << '\n';
    }
    std::cout << asb::telemetry::formatForzaTelemetrySummary(config, stats)
              << std::flush;

    // A runtime feedback write failure (exit 4) is recoverable by the Tray
    // only when reported as an interruption. Mirror BridgeCommand: prove the
    // selected interface disappeared before claiming physical loss, otherwise
    // report feedback loss. Explicit stop requests keep the normal path.
    if (sessionControl && exitCode == 4 && !stopRequested()) {
        sessionControl->markProgress(asb::platform::SessionProgress::PhysicalLost);
        std::string enumerationError;
        const auto devices = asb::platform::enumerateHidDevices(enumerationError);
        const bool deviceGone =
            enumerationError.empty() &&
            std::none_of(devices.begin(), devices.end(),
                         [&device](const auto& candidate) {
                             return candidate.path == device->info().path;
                         });
        sessionControl->markInterrupted(
            deviceGone ? asb::platform::SessionInterruption::PhysicalDisconnected
                       : asb::platform::SessionInterruption::FeedbackLost);
    }

    if (exitCode == 0 && !cleanup.triggersOk) {
        exitCode = 5;
        exitMessage = "Forza telemetry automatic trigger reset failed: " +
                      cleanup.triggerError;
    }
    if (exitCode == 0 && !cleanup.rumbleOk) {
        exitCode = 12;
        exitMessage = "Forza telemetry automatic grip-rumble stop failed: " +
                      cleanup.rumbleError;
    }
    if (exitCode != 0) {
        if (!exitMessage.empty()) std::cerr << exitMessage << '\n';
        return failSession(exitCode, exitMessage.empty()
                                         ? std::string_view("Forza telemetry stopped with an error.")
                                         : std::string_view(exitMessage));
    }

    if (sessionControl) {
        std::string publishError;
        if (!sessionControl->publish(
                asb::platform::SessionPhase::Stopped, 0,
                "Forza telemetry stopped and controller state restored.",
                publishError)) {
            std::cerr << "Forza telemetry session completion status failed: "
                      << publishError << '\n';
            return 13;
        }
    }
    std::cout << "LT and RT reset to Normal; grip rumble stopped.\n";
    return 0;
}

} // namespace asb::cli
