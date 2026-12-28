#include "telemetry/ForzaUdpReceiver.h"

namespace asb::telemetry {
namespace {

class UnsupportedForzaUdpReceiver final : public ForzaUdpReceiver {
public:
    bool bind(std::uint16_t, std::string& error) override {
        error = "Forza telemetry UDP receiver is only available on Windows.";
        return false;
    }

    bool receive(std::vector<std::uint8_t>& datagram,
                 std::chrono::milliseconds,
                 std::string& error) override {
        datagram.clear();
        error = "Forza telemetry UDP receiver is only available on Windows.";
        return false;
    }

    void close() noexcept override {}
};

} // namespace

std::unique_ptr<ForzaUdpReceiver> createForzaUdpReceiver() {
    return std::make_unique<UnsupportedForzaUdpReceiver>();
}

} // namespace asb::telemetry
