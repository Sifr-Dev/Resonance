import Foundation
import ResonanceCore

#if canImport(Darwin)
import Darwin
#elseif canImport(Glibc)
import Glibc
#endif

let testStreamType: Int32 = {
    #if canImport(Glibc)
    return Int32(SOCK_STREAM.rawValue)
    #else
    return SOCK_STREAM
    #endif
}()

/// A one-connection loopback HTTP fixture. Tests use real sockets, exactly as
/// the Android JVM suite does, so the framing, timeout and redirect contracts
/// are not asserted against a mock stream.
final class LoopbackServer {
    let port: UInt16
    private let listenDescriptor: Int32
    private let handler: (Int32) -> Void
    private let lock = NSLock()
    private var clientDescriptor: Int32 = -1
    private var started = false
    private var stopped = false

    init(handler: @escaping (Int32) -> Void) throws {
        self.handler = handler
        let descriptor = socket(AF_INET, testStreamType, 0)
        guard descriptor >= 0 else { throw POSIXTestError(errno: errno) }
        var reuse: Int32 = 1
        setsockopt(descriptor, SOL_SOCKET, SO_REUSEADDR, &reuse, socklen_t(MemoryLayout<Int32>.size))

        var address = sockaddr_in()
        address.sin_family = sa_family_t(AF_INET)
        address.sin_port = 0
        address.sin_addr.s_addr = inet_addr("127.0.0.1")
        let bindResult = withUnsafePointer(to: &address) { pointer in
            pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                bind(descriptor, $0, socklen_t(MemoryLayout<sockaddr_in>.size))
            }
        }
        guard bindResult == 0 else {
            close(descriptor)
            throw POSIXTestError(errno: errno)
        }
        guard listen(descriptor, 4) == 0 else {
            close(descriptor)
            throw POSIXTestError(errno: errno)
        }
        var length = socklen_t(MemoryLayout<sockaddr_in>.size)
        let nameResult = withUnsafeMutablePointer(to: &address) { pointer in
            pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                getsockname(descriptor, $0, &length)
            }
        }
        guard nameResult == 0 else {
            close(descriptor)
            throw POSIXTestError(errno: errno)
        }
        self.port = UInt16(bigEndian: address.sin_port)
        self.listenDescriptor = descriptor
    }

    func start() {
        lock.lock()
        guard !started, !stopped else {
            lock.unlock()
            return
        }
        started = true
        lock.unlock()
        DispatchQueue.global(qos: .userInitiated).async { [self] in
            let accepted = accept(listenDescriptor, nil, nil)
            guard accepted >= 0 else { return }
            lock.lock()
            clientDescriptor = accepted
            let isStopped = stopped
            lock.unlock()
            if isStopped {
                close(accepted)
                return
            }
            handler(accepted)
            shutdown(accepted, Int32(SHUT_RDWR))
            close(accepted)
            lock.lock()
            clientDescriptor = -1
            lock.unlock()
        }
    }

    func stop() {
        lock.lock()
        guard !stopped else {
            lock.unlock()
            return
        }
        stopped = true
        let client = clientDescriptor
        clientDescriptor = -1
        lock.unlock()
        shutdown(listenDescriptor, Int32(SHUT_RDWR))
        close(listenDescriptor)
        if client >= 0 {
            shutdown(client, Int32(SHUT_RDWR))
            close(client)
        }
    }

    static func readRequestHead(_ descriptor: Int32) -> String {
        var bytes: [UInt8] = []
        var byte: UInt8 = 0
        while bytes.count < 8_192 {
            let count = recv(descriptor, &byte, 1, 0)
            if count <= 0 { break }
            bytes.append(byte)
            if bytes.count >= 4,
               bytes[bytes.count - 4] == 13,
               bytes[bytes.count - 3] == 10,
               bytes[bytes.count - 2] == 13,
               bytes[bytes.count - 1] == 10 {
                break
            }
        }
        return String(decoding: bytes, as: UTF8.self)
    }

    static func writeAll(_ descriptor: Int32, _ text: String) {
        let data = Array(text.utf8)
        var offset = 0
        while offset < data.count {
            let written = data.withUnsafeBytes { buffer -> Int in
                guard let base = buffer.baseAddress else { return -1 }
                #if canImport(Glibc)
                return send(descriptor, base.advanced(by: offset), data.count - offset, Int32(MSG_NOSIGNAL))
                #else
                return send(descriptor, base.advanced(by: offset), data.count - offset, 0)
                #endif
            }
            if written <= 0 { break }
            offset += written
        }
    }
}

struct POSIXTestError: Error {
    let errno: Int32
}

struct StaticResolver: HostResolver {
    let addresses: [ResolvedAddress]

    func resolve(host: String) throws -> [ResolvedAddress] {
        addresses
    }
}

extension LoopbackServer {
    /// Starts a server that reads the request head, optionally pauses, then
    /// writes a fixed response.
    convenience init(
        response: String?,
        delayBeforeResponse: TimeInterval = 0,
        readRequest: Bool = true,
        onRequest: ((String) -> Void)? = nil
    ) throws {
        try self.init { descriptor in
            if readRequest {
                let request = LoopbackServer.readRequestHead(descriptor)
                onRequest?(request)
            }
            if delayBeforeResponse > 0 {
                Thread.sleep(forTimeInterval: delayBeforeResponse)
            }
            if let response {
                LoopbackServer.writeAll(descriptor, response)
            }
        }
    }
}
