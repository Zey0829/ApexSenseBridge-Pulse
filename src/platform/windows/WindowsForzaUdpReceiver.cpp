#include "telemetry/ForzaUdpReceiver.h"

#ifndef WIN32_LEAN_AND_MEAN
#define WIN32_LEAN_AND_MEAN
#endif
#ifndef NOMINMAX
#define NOMINMAX
#endif
#include <winsock2.h>
#include <ws2tcpip.h>

#include <algorithm>
#include <array>
#include <chrono>

namespace asb::telemetry {
namespace {

constexpr std::size_t kReceiveBufferSize = 4096;

class WindowsForzaUdpReceiver final : public ForzaUdpReceiver {
public:
    ~WindowsForzaUdpReceiver() override { close(); }

    bool bind(std::uint16_t port, std::string& error) override {
        close();
        error.clear();
        WSADATA data{};
        const int startup = WSAStartup(MAKEWORD(2, 2), &data);
        if (startup != 0) {
            error = "WSAStartup failed with code " + std::to_string(startup) + ".";
            return false;
        }
        winsockStarted_ = true;

        socket_ = socket(AF_INET, SOCK_DGRAM, IPPROTO_UDP);
        if (socket_ == INVALID_SOCKET) {
            const int code = WSAGetLastError();
            error = "UDP socket creation failed (WSA error " + std::to_string(code) + ").";
            close();
            return false;
        }

        sockaddr_in address{};
        address.sin_family = AF_INET;
        address.sin_port = htons(port);
        address.sin_addr.s_addr = htonl(INADDR_LOOPBACK);
        if (::bind(socket_, reinterpret_cast<const sockaddr*>(&address),
                   static_cast<int>(sizeof(address))) == SOCKET_ERROR) {
            const int code = WSAGetLastError();
            if (code == WSAEADDRINUSE) {
                error = "UDP port " + std::to_string(port) +
                        " on 127.0.0.1 is already in use (port is occupied).";
            } else if (code == WSAEACCES) {
                error = "UDP port " + std::to_string(port) +
                        " on 127.0.0.1 is reserved or access is denied.";
            } else {
                error = "UDP bind on 127.0.0.1:" + std::to_string(port) +
                        " failed (WSA error " + std::to_string(code) + ").";
            }
            close();
            return false;
        }
        bound_ = true;
        return true;
    }

    bool receive(std::vector<std::uint8_t>& datagram,
                 std::chrono::milliseconds timeout,
                 std::string& error) override {
        error.clear();
        datagram.clear();
        if (!bound_ || socket_ == INVALID_SOCKET) {
            error = "Forza UDP receiver is not bound.";
            return false;
        }
        const auto deadline = std::chrono::steady_clock::now() +
                              (std::max)(timeout, std::chrono::milliseconds(0));
        for (;;) {
            const auto now = std::chrono::steady_clock::now();
            auto remaining = std::chrono::duration_cast<std::chrono::milliseconds>(
                deadline - now);
            if (remaining.count() < 0) remaining = std::chrono::milliseconds(0);
            const auto wait = (std::min)(remaining, std::chrono::milliseconds(50));

            fd_set readSet;
            FD_ZERO(&readSet);
            FD_SET(socket_, &readSet);
            timeval tv{};
            tv.tv_sec = static_cast<long>(wait.count() / 1000);
            tv.tv_usec = static_cast<long>((wait.count() % 1000) * 1000);
            const int ready = select(0, &readSet, nullptr, nullptr, &tv);
            if (ready == SOCKET_ERROR) {
                const int code = WSAGetLastError();
                error = "UDP select failed (WSA error " + std::to_string(code) + ").";
                return false;
            }
            if (ready > 0 && FD_ISSET(socket_, &readSet)) {
                std::array<std::uint8_t, kReceiveBufferSize> buffer{};
                sockaddr_in from{};
                int fromLength = static_cast<int>(sizeof(from));
                const int received = recvfrom(
                    socket_, reinterpret_cast<char*>(buffer.data()),
                    static_cast<int>(buffer.size()), 0,
                    reinterpret_cast<sockaddr*>(&from), &fromLength);
                if (received == SOCKET_ERROR) {
                    const int code = WSAGetLastError();
                    if (code == WSAEWOULDBLOCK || code == WSAEMSGSIZE) {
                        // Spurious readiness or an oversized datagram that is
                        // not a Forza Dash packet; ignore and retry.
                    } else if (code == WSAECONNRESET) {
                        // Earlier ICMP unreachable; ignore and retry.
                    } else {
                        error = "UDP recvfrom failed (WSA error " +
                                std::to_string(code) + ").";
                        return false;
                    }
                } else {
                    datagram.assign(buffer.begin(), buffer.begin() + received);
                    return true;
                }
            }
            if (std::chrono::steady_clock::now() >= deadline) {
                datagram.clear();
                return false;
            }
        }
    }

    void close() noexcept override {
        if (socket_ != INVALID_SOCKET) {
            closesocket(socket_);
            socket_ = INVALID_SOCKET;
        }
        if (winsockStarted_) {
            WSACleanup();
            winsockStarted_ = false;
        }
        bound_ = false;
    }

private:
    SOCKET socket_ = INVALID_SOCKET;
    bool winsockStarted_ = false;
    bool bound_ = false;
};

} // namespace

std::unique_ptr<ForzaUdpReceiver> createForzaUdpReceiver() {
    return std::make_unique<WindowsForzaUdpReceiver>();
}

} // namespace asb::telemetry
