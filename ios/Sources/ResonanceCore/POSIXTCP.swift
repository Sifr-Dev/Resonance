import Foundation

#if canImport(Darwin)
import Darwin
#elseif canImport(Glibc)
import Glibc
#endif

/// A non-blocking POSIX TCP connection with per-call deadlines. Used by the
/// app and by portable Linux loopback tests, so the timing and framing engine
/// is exercised against real sockets outside Xcode.
public final class POSIXConnection: ProbeConnection, @unchecked Sendable {
    private let fd: Int32
    private let lock = NSLock()
    private var closed = false

    init(fileDescriptor: Int32) {
        self.fd = fileDescriptor
        #if canImport(Darwin)
        var one: Int32 = 1
        setsockopt(fd, SOL_SOCKET, SO_NOSIGPIPE, &one, socklen_t(MemoryLayout<Int32>.size))
        #endif
        var noDelay: Int32 = 1
        setsockopt(fd, Int32(IPPROTO_TCP), TCP_NODELAY, &noDelay, socklen_t(MemoryLayout<Int32>.size))
    }

    public func write(_ data: Data, timeoutMillis: Int) throws {
        guard !data.isEmpty else { return }
        let deadline = monotonicNanos() + Int64(max(1, timeoutMillis)) * 1_000_000
        try data.withUnsafeBytes { rawBuffer in
            guard let base = rawBuffer.baseAddress else { return }
            var offset = 0
            while offset < rawBuffer.count {
                try waitForEvent(events: Int16(POLLOUT), deadline: deadline)
                #if canImport(Glibc)
                let written = send(fd, base.advanced(by: offset), rawBuffer.count - offset, Int32(MSG_NOSIGNAL))
                #else
                let written = send(fd, base.advanced(by: offset), rawBuffer.count - offset, 0)
                #endif
                if written > 0 {
                    offset += written
                } else if written == 0 {
                    throw ProbeIOError.failure(EPIPE)
                } else if errno == EAGAIN || errno == EWOULDBLOCK {
                    continue
                } else if errno == EINTR {
                    continue
                } else {
                    throw ProbeIOError.failure(errno)
                }
            }
        }
    }

    public func read(maxLength: Int, timeoutMillis: Int) throws -> Data? {
        if maxLength <= 0 { return Data() }
        let deadline = monotonicNanos() + Int64(max(1, timeoutMillis)) * 1_000_000
        let capacity = min(maxLength, 64 * 1_024)
        var buffer = [UInt8](repeating: 0, count: capacity)
        while true {
            try waitForEvent(events: Int16(POLLIN), deadline: deadline)
            let count = buffer.withUnsafeMutableBytes { rawBuffer -> Int in
                guard let base = rawBuffer.baseAddress else { return -1 }
                return recv(fd, base, rawBuffer.count, 0)
            }
            if count > 0 {
                return Data(buffer[0..<count])
            }
            if count == 0 { return nil }
            if errno == EAGAIN || errno == EWOULDBLOCK || errno == EINTR { continue }
            throw ProbeIOError.failure(errno)
        }
    }

    public func close() {
        lock.lock()
        guard !closed else {
            lock.unlock()
            return
        }
        closed = true
        lock.unlock()
        shutdown(fd, Int32(SHUT_RDWR))
        systemClose(fd)
    }

    private func waitForEvent(events: Int16, deadline: Int64) throws {
        while true {
            let remainingNanos = deadline - monotonicNanos()
            if remainingNanos <= 0 { throw ProbeIOError.timeout }
            let remainingMillis = max(1, Int(remainingNanos / 1_000_000))
            var descriptor = pollfd(fd: fd, events: events, revents: 0)
            let status = poll(&descriptor, 1, Int32(min(remainingMillis, Int(Int32.max))))
            if status == 0 { throw ProbeIOError.timeout }
            if status < 0 {
                if errno == EINTR { continue }
                throw ProbeIOError.failure(errno)
            }
            if descriptor.revents & Int16(POLLNVAL) != 0 {
                throw ProbeIOError.failure(EBADF)
            }
            return
        }
    }
}

public struct POSIXTCPTransport: ProbeTransport {
    public init() {}

    public func connectTCP(address: ResolvedAddress, port: UInt16, timeoutMillis: Int) throws -> any ProbeConnection {
        let descriptor: Int32
        if address.family == .ipv6 {
            descriptor = try connectIPv6(address.host, port: port, timeoutMillis: timeoutMillis)
        } else {
            descriptor = try connectIPv4(address.host, port: port, timeoutMillis: timeoutMillis)
        }
        return POSIXConnection(fileDescriptor: descriptor)
    }

    /// Plain TCP measurements are fully supported on every platform. TLS is
    /// provided by the Apple Security implementation when the framework is
    /// available; Linux callers use this transport for HTTP fixtures.
    public func upgradeTLS(
        _ connection: any ProbeConnection,
        serverName: String,
        timeoutMillis: Int
    ) throws -> TLSUpgrade {
        #if canImport(Security)
        return try SecureTransportConnection.upgrade(
            connection,
            serverName: serverName,
            timeoutMillis: timeoutMillis
        )
        #else
        throw TLSFailure.unsupported
        #endif
    }

    private func connectIPv4(_ host: String, port: UInt16, timeoutMillis: Int) throws -> Int32 {
        var address = sockaddr_in()
        address.sin_family = sa_family_t(AF_INET)
        address.sin_port = port.bigEndian
        guard host.withCString({ inet_pton(AF_INET, $0, &address.sin_addr) }) == 1 else {
            throw ProbeIOError.failure(EINVAL)
        }
        let descriptor = socket(AF_INET, socketStreamType, 0)
        guard descriptor >= 0 else { throw ProbeIOError.failure(errno) }
        do {
            try connect(
                descriptor: descriptor,
                address: &address,
                length: socklen_t(MemoryLayout<sockaddr_in>.size),
                timeoutMillis: timeoutMillis
            )
            return descriptor
        } catch {
            systemClose(descriptor)
            throw error
        }
    }

    private func connectIPv6(_ host: String, port: UInt16, timeoutMillis: Int) throws -> Int32 {
        let parts = host.split(separator: "%", maxSplits: 1, omittingEmptySubsequences: false)
        let numeric = String(parts[0])
        var address = sockaddr_in6()
        address.sin6_family = sa_family_t(AF_INET6)
        address.sin6_port = port.bigEndian
        if parts.count == 2 {
            address.sin6_scope_id = if_nametoindex(String(parts[1]))
        }
        guard numeric.withCString({ inet_pton(AF_INET6, $0, &address.sin6_addr) }) == 1 else {
            throw ProbeIOError.failure(EINVAL)
        }
        let descriptor = socket(AF_INET6, socketStreamType, 0)
        guard descriptor >= 0 else { throw ProbeIOError.failure(errno) }
        do {
            try connect(
                descriptor: descriptor,
                address: &address,
                length: socklen_t(MemoryLayout<sockaddr_in6>.size),
                timeoutMillis: timeoutMillis
            )
            return descriptor
        } catch {
            systemClose(descriptor)
            throw error
        }
    }

    private func connect<T>(
        descriptor: Int32,
        address: inout T,
        length: socklen_t,
        timeoutMillis: Int
    ) throws {
        let flags = fcntl(descriptor, F_GETFL, 0)
        fcntl(descriptor, F_SETFL, flags | O_NONBLOCK)

        let result = withUnsafePointer(to: &address) { pointer in
            pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                systemConnect(descriptor, $0, length)
            }
        }
        if result == 0 { return }
        guard errno == EINPROGRESS else { throw ProbeIOError.failure(errno) }

        let deadline = monotonicNanos() + Int64(max(1, timeoutMillis)) * 1_000_000
        while true {
            let remainingNanos = deadline - monotonicNanos()
            if remainingNanos <= 0 { throw ProbeIOError.timeout }
            var pollDescriptor = pollfd(fd: descriptor, events: Int16(POLLOUT), revents: 0)
            let status = poll(&pollDescriptor, 1, Int32(min(max(1, remainingNanos / 1_000_000), Int64(Int32.max))))
            if status == 0 { throw ProbeIOError.timeout }
            if status < 0 {
                if errno == EINTR { continue }
                throw ProbeIOError.failure(errno)
            }
            var code: Int32 = 0
            var codeLength = socklen_t(MemoryLayout<Int32>.size)
            guard getsockopt(descriptor, SOL_SOCKET, SO_ERROR, &code, &codeLength) == 0 else {
                throw ProbeIOError.failure(errno)
            }
            if code == 0 { return }
            throw ProbeIOError.failure(code)
        }
    }
}

@inline(__always)
private func systemClose(_ descriptor: Int32) {
    #if canImport(Glibc)
    Glibc.close(descriptor)
    #else
    Darwin.close(descriptor)
    #endif
}

@inline(__always)
private func systemConnect(_ descriptor: Int32, _ address: UnsafePointer<sockaddr>, _ length: socklen_t) -> Int32 {
    #if canImport(Glibc)
    return Glibc.connect(descriptor, address, length)
    #else
    return Darwin.connect(descriptor, address, length)
    #endif
}
