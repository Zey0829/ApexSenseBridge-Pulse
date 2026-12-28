#pragma once

#include <chrono>
#include <cstdint>
#include <memory>
#include <string>
#include <vector>

namespace asb::telemetry {

class ForzaUdpReceiver {
public:
    virtual ~ForzaUdpReceiver() = default;

    // Binds 127.0.0.1:port (UDP). Never sets SO_REUSEADDR.
    virtual bool bind(std::uint16_t port, std::string& error) = 0;

    // Waits up to timeout for a datagram and returns true with the newest
    // datagram read. Returns false with empty error on timeout; on a socket
    // failure returns false with error set.
    virtual bool receive(std::vector<std::uint8_t>& datagram,
                         std::chrono::milliseconds timeout,
                         std::string& error) = 0;

    virtual void close() noexcept = 0;
};

[[nodiscard]] std::unique_ptr<ForzaUdpReceiver> createForzaUdpReceiver();

} // namespace asb::telemetry
