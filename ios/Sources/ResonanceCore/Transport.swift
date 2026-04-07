import Foundation

#if canImport(Darwin)
import Darwin
#elseif canImport(Glibc)
import Glibc
#endif

public enum AddressFamily: String, Codable, Sendable {
    case ipv4
    case ipv6
}

public struct ResolvedAddress: Equatable, Sendable {
    public var host: String
    public var family: AddressFamily

    public init(host: String, family: AddressFamily) {
        self.host = host
        self.family = family
    }
}

public protocol HostResolver: Sendable {
    func resolve(host: String) throws -> [ResolvedAddress]
}

public struct HostResolverError: Error, Equatable, LocalizedError, Sendable {
    public let message: String
    public var errorDescription: String? { message }

    public init(_ message: String) {
        self.message = message
    }
}

/// Resolves through the platform's configured resolver (including its cache),
/// not a hard-coded DNS-over-HTTPS service.
public struct SystemHostResolver: HostResolver {
    public init() {}

    public func resolve(host: String) throws -> [ResolvedAddress] {
        // Numeric addresses do not require a DNS transaction. Handling them
        // directly also keeps loopback measurements working in environments
        // where AI_ADDRCONFIG excludes the only configured interface.
        if host.contains(":") {
            var address = in6_addr()
            if host.withCString({ inet_pton(AF_INET6, $0, &address) }) == 1 {
                return [ResolvedAddress(host: host.lowercased(), family: .ipv6)]
            }
        } else if host.allSatisfy({ $0.isNumber || $0 == "." }) {
            var address = in_addr()
            if host.withCString({ inet_pton(AF_INET, $0, &address) }) == 1 {
                return [ResolvedAddress(host: host, family: .ipv4)]
            }
        }

        var hints = addrinfo()
        hints.ai_family = AF_UNSPEC
        hints.ai_socktype = socketStreamType
        hints.ai_flags = AI_ADDRCONFIG

        var result: UnsafeMutablePointer<addrinfo>?
        let status = getaddrinfo(host, nil, &hints, &result)
        guard status == 0, let first = result else {
            let message = String(cString: gai_strerror(status))
            throw HostResolverError(message.isEmpty ? "The system resolver could not resolve this hostname." : message)
        }
        defer { freeaddrinfo(first) }

        var addresses: [ResolvedAddress] = []
        var seen = Set<String>()
        var cursor: UnsafeMutablePointer<addrinfo>? = first
        while let info = cursor {
            var buffer = [CChar](repeating: 0, count: Int(NI_MAXHOST))
            let nameStatus = getnameinfo(
                info.pointee.ai_addr,
                info.pointee.ai_addrlen,
                &buffer,
                socklen_t(buffer.count),
                nil,
                0,
                NI_NUMERICHOST
            )
            if nameStatus == 0 {
                let numeric = String(cString: buffer)
                if !numeric.isEmpty && seen.insert(numeric).inserted {
                    addresses.append(ResolvedAddress(
                        host: numeric,
                        family: info.pointee.ai_family == AF_INET6 ? .ipv6 : .ipv4
                    ))
                }
            }
            cursor = info.pointee.ai_next
        }
        guard !addresses.isEmpty else {
            throw HostResolverError("No addresses returned")
        }
        return addresses
    }
}

public final class ProbeConnectionRecord: @unchecked Sendable {
    private let lock = NSLock()
    private var cancelled = false
    private var connection: (any ProbeConnection)?

    public init() {}

    public var isCancelled: Bool {
        lock.lock()
        defer { lock.unlock() }
        return cancelled
    }

    public func checkCancellation() throws {
        if isCancelled { throw CancellationError() }
    }

    public func setConnection(_ connection: any ProbeConnection) {
        lock.lock()
        if cancelled {
            lock.unlock()
            connection.close()
            return
        }
        self.connection = connection
        lock.unlock()
    }

    public func clearConnection() {
        lock.lock()
        connection = nil
        lock.unlock()
    }

    public func cancel() {
        lock.lock()
        cancelled = true
        let active = connection
        connection = nil
        lock.unlock()
        active?.close()
    }
}

struct ProbeTimeoutError: Error {}
struct ProbeEOFError: Error {}

enum ProbeIOError: Error, Equatable {
    case timeout
    case failure(Int32)
}

struct HTTPProtocolError: Error, Equatable {
    let message: String
}

struct BodyLimitError: Error, Equatable {
    let contentLength: Int64?
}

public enum TLSFailure: Error, Equatable, Sendable {
    case certificate
    case handshake(String)
    case unsupported
}

public struct TLSInfo: Equatable, Sendable {
    public var protocolName: String
    public var cipherSuite: String

    public init(protocolName: String, cipherSuite: String) {
        self.protocolName = protocolName
        self.cipherSuite = cipherSuite
    }
}

public struct TLSUpgrade: Sendable {
    public var connection: any ProbeConnection
    public var info: TLSInfo

    public init(connection: any ProbeConnection, info: TLSInfo) {
        self.connection = connection
        self.info = info
    }
}

public protocol ProbeConnection: AnyObject, Sendable {
    /// Writes all bytes or throws. Timeouts are per call and are expressed in
    /// milliseconds so the engine can bound each stage against the total.
    func write(_ data: Data, timeoutMillis: Int) throws
    /// Returns at most `maxLength` bytes, or `nil` at orderly EOF.
    func read(maxLength: Int, timeoutMillis: Int) throws -> Data?
    /// Idempotent and safe to call from another thread while a read is blocked.
    func close()
}

public protocol ProbeTransport: Sendable {
    func connectTCP(address: ResolvedAddress, port: UInt16, timeoutMillis: Int) throws -> any ProbeConnection
    func upgradeTLS(
        _ connection: any ProbeConnection,
        serverName: String,
        timeoutMillis: Int
    ) throws -> TLSUpgrade
}

let socketStreamType: Int32 = {
    #if canImport(Glibc)
    return Int32(SOCK_STREAM.rawValue)
    #else
    return SOCK_STREAM
    #endif
}()

/// Runs a synchronous resolver on a worker thread and gives it a hard
/// deadline. `getaddrinfo` has no portable cancellation handle, so a timed-out
/// lookup may finish on its worker after the measurement has already recorded
/// DNS_TIMEOUT; its result is ignored.
func resolveWithTimeout(
    _ resolver: any HostResolver,
    host: String,
    timeoutMillis: Int
) throws -> [ResolvedAddress] {
    let semaphore = DispatchSemaphore(value: 0)
    let lock = NSLock()
    final class Box: @unchecked Sendable {
        var result: Result<[ResolvedAddress], Error> = .failure(HostResolverError("No addresses returned"))
    }
    let box = Box()
    DispatchQueue.global(qos: .userInitiated).async {
        let value = Result { try resolver.resolve(host: host) }
        lock.lock()
        box.result = value
        lock.unlock()
        semaphore.signal()
    }
    if semaphore.wait(timeout: .now() + .milliseconds(timeoutMillis)) == .timedOut {
        throw ProbeTimeoutError()
    }
    lock.lock()
    defer { lock.unlock() }
    return try box.result.get()
}

extension DispatchTimeInterval {
    static func millis(_ value: Int) -> DispatchTimeInterval { .milliseconds(value) }
}
