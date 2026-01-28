import Foundation

#if canImport(Security)
import Security
#if canImport(Darwin)
import Darwin
#elseif canImport(Glibc)
import Glibc
#endif

/// A TLS session layered over the measured TCP connection using Apple's
/// SecureTransport. `Network.framework` combines TCP and TLS handshakes in a
/// single connection state, which would erase the separate TCP and TLS stage
/// timings the product contract requires; SecureTransport keeps the measured
/// socket and exposes an explicit handshake boundary.
///
/// The platform trust store and an SSL policy for the requested host are used.
/// There is no trust-all path in production: a failed evaluation is a
/// `TLS_CERTIFICATE` measurement failure.
final class SecureTransportConnection: ProbeConnection, @unchecked Sendable {
    private enum IOFailure {
        case timeout
        case failure
    }

    private let base: any ProbeConnection
    private let context: SSLContext
    private var ioTimeoutMillis = 1_000
    private var ioFailure: IOFailure?

    private init(base: any ProbeConnection, context: SSLContext) {
        self.base = base
        self.context = context
    }

    static func upgrade(
        _ connection: any ProbeConnection,
        serverName: String,
        timeoutMillis: Int
    ) throws -> TLSUpgrade {
        guard let context = SSLCreateContext(nil, .clientSide, .streamType) else {
            throw TLSFailure.handshake("SecureTransport context unavailable")
        }
        let session = SecureTransportConnection(base: connection, context: context)
        let reference = Unmanaged.passUnretained(session).toOpaque()
        SSLSetIOFuncs(context, secureReadCallback, secureWriteCallback)
        SSLSetConnection(context, reference)
        let nameStatus = serverName.withCString { name in
            SSLSetPeerDomainName(context, name, serverName.utf8.count)
        }
        guard nameStatus == errSecSuccess else {
            CFRelease(context)
            throw TLSFailure.handshake("Could not set the TLS server name")
        }

        let deadline = monotonicNanos() + Int64(max(1, timeoutMillis)) * 1_000_000
        while true {
            session.ioTimeoutMillis = max(1, Int((deadline - monotonicNanos()) / 1_000_000))
            let status = SSLHandshake(context)
            if status == errSecSuccess { break }
            try session.throwIOFailureIfNeeded()
            if status == errSSLWouldBlock {
                if monotonicNanos() >= deadline { throw ProbeIOError.timeout }
                continue
            }
            CFRelease(context)
            throw TLSFailure.handshake("TLS handshake failed with status \(status)")
        }

        var trust: SecTrust?
        let trustStatus = SSLCopyPeerTrust(context, &trust)
        guard trustStatus == errSecSuccess, let trust else {
            CFRelease(context)
            throw TLSFailure.handshake("Could not read the peer certificate")
        }
        let policy = SecPolicyCreateSSL(true, serverName as CFString)
        SecTrustSetPolicies(trust, [policy] as CFArray)
        var trustError: CFError?
        guard SecTrustEvaluateWithError(trust, &trustError) else {
            CFRelease(context)
            throw TLSFailure.certificate
        }

        return TLSUpgrade(connection: session, info: TLSInfo(
            protocolName: session.negotiatedProtocol(),
            cipherSuite: session.negotiatedCipher()
        ))
    }

    func write(_ data: Data, timeoutMillis: Int) throws {
        guard !data.isEmpty else { return }
        let deadline = monotonicNanos() + Int64(max(1, timeoutMillis)) * 1_000_000
        try data.withUnsafeBytes { rawBuffer in
            guard let baseAddress = rawBuffer.baseAddress else { return }
            var processed = 0
            while processed < rawBuffer.count {
                var written = 0
                ioFailure = nil
                ioTimeoutMillis = max(1, Int((deadline - monotonicNanos()) / 1_000_000))
                let status = SSLWrite(
                    context,
                    baseAddress.advanced(by: processed),
                    rawBuffer.count - processed,
                    &written
                )
                processed += written
                if status == errSecSuccess {
                    if written == 0 { throw ProbeIOError.failure(EPIPE) }
                    continue
                }
                try throwIOFailureIfNeeded()
                if status == errSSLWouldBlock {
                    if monotonicNanos() >= deadline { throw ProbeIOError.timeout }
                    continue
                }
                throw ProbeIOError.failure(EPIPE)
            }
        }
    }

    func read(maxLength: Int, timeoutMillis: Int) throws -> Data? {
        if maxLength <= 0 { return Data() }
        let deadline = monotonicNanos() + Int64(max(1, timeoutMillis)) * 1_000_000
        var buffer = [UInt8](repeating: 0, count: min(maxLength, 64 * 1_024))
        while true {
            var processed = 0
            ioFailure = nil
            ioTimeoutMillis = max(1, Int((deadline - monotonicNanos()) / 1_000_000))
            let status = buffer.withUnsafeMutableBytes { rawBuffer -> OSStatus in
                guard let baseAddress = rawBuffer.baseAddress else { return errSecParam }
                return SSLRead(context, baseAddress, rawBuffer.count, &processed)
            }
            if processed > 0 {
                return Data(buffer[0..<processed])
            }
            if status == errSecSuccess { return nil }
            if status == errSSLClosedGraceful || status == errSSLClosedNoNotify {
                return nil
            }
            try throwIOFailureIfNeeded()
            if status == errSSLWouldBlock {
                if monotonicNanos() >= deadline { throw ProbeIOError.timeout }
                continue
            }
            throw ProbeIOError.failure(EPIPE)
        }
    }

    func close() {
        SSLClose(context)
        CFRelease(context)
        base.close()
    }

    fileprivate func performRead(_ destination: UnsafeMutableRawPointer, _ length: UnsafeMutablePointer<Int>) -> OSStatus {
        let requested = max(1, length.pointee)
        do {
            guard let data = try base.read(maxLength: requested, timeoutMillis: ioTimeoutMillis) else {
                length.pointee = 0
                return errSSLClosedGraceful
            }
            if data.isEmpty {
                length.pointee = 0
                return errSSLWouldBlock
            }
            data.copyBytes(to: destination.assumingMemoryBound(to: UInt8.self), count: data.count)
            length.pointee = data.count
            return errSecSuccess
        } catch let error as ProbeIOError {
            length.pointee = 0
            ioFailure = error == .timeout ? .timeout : .failure
            return errSSLWouldBlock
        } catch {
            length.pointee = 0
            ioFailure = .failure
            return errSSLClosedAbort
        }
    }

    fileprivate func performWrite(_ source: UnsafeRawPointer, _ length: UnsafeMutablePointer<Int>) -> OSStatus {
        let count = length.pointee
        guard count > 0 else { return errSecSuccess }
        let data = Data(bytes: source, count: count)
        do {
            try base.write(data, timeoutMillis: ioTimeoutMillis)
            return errSecSuccess
        } catch let error as ProbeIOError {
            ioFailure = error == .timeout ? .timeout : .failure
            return errSSLWouldBlock
        } catch {
            ioFailure = .failure
            return errSSLClosedAbort
        }
    }

    private func throwIOFailureIfNeeded() throws {
        switch ioFailure {
        case .timeout: throw ProbeIOError.timeout
        case .failure: throw ProbeIOError.failure(EPIPE)
        case nil: break
        }
    }

    private func negotiatedProtocol() -> String {
        var version: SSLProtocol = .tlsProtocol12
        if SSLGetNegotiatedProtocolVersion(context, &version) != errSecSuccess {
            return "unknown"
        }
        switch version {
        case .tlsProtocol13: return "TLSv1.3"
        case .tlsProtocol12: return "TLSv1.2"
        case .tlsProtocol11: return "TLSv1.1"
        case .sslProtocol3: return "SSLv3"
        default: return "unknown"
        }
    }

    private func negotiatedCipher() -> String {
        var cipher: SSLCipherSuite = 0
        guard SSLGetNegotiatedCipher(context, &cipher) == errSecSuccess else {
            return "unknown"
        }
        switch UInt16(cipher) {
        case 0x1301: return "TLS_AES_128_GCM_SHA256"
        case 0x1302: return "TLS_AES_256_GCM_SHA384"
        case 0x1303: return "TLS_CHACHA20_POLY1305_SHA256"
        case 0xC02B: return "TLS_ECDHE_ECDSA_WITH_AES_128_GCM_SHA256"
        case 0xC02C: return "TLS_ECDHE_ECDSA_WITH_AES_256_GCM_SHA384"
        case 0xC02F: return "TLS_ECDHE_RSA_WITH_AES_128_GCM_SHA256"
        case 0xC030: return "TLS_ECDHE_RSA_WITH_AES_256_GCM_SHA384"
        case 0xCCA8: return "TLS_ECDHE_RSA_WITH_CHACHA20_POLY1305_SHA256"
        case 0xCCA9: return "TLS_ECDHE_ECDSA_WITH_CHACHA20_POLY1305_SHA256"
        case 0x009C: return "TLS_RSA_WITH_AES_128_GCM_SHA256"
        case 0x009D: return "TLS_RSA_WITH_AES_256_GCM_SHA384"
        default: return String(format: "0x%04X", cipher)
        }
    }
}

private func secureReadCallback(
    _ reference: SSLConnectionRef,
    _ data: UnsafeMutableRawPointer,
    _ length: UnsafeMutablePointer<Int>
) -> OSStatus {
    let connection = Unmanaged<SecureTransportConnection>.fromOpaque(reference).takeUnretainedValue()
    return connection.performRead(data, length)
}

private func secureWriteCallback(
    _ reference: SSLConnectionRef,
    _ data: UnsafeRawPointer,
    _ length: UnsafeMutablePointer<Int>
) -> OSStatus {
    let connection = Unmanaged<SecureTransportConnection>.fromOpaque(reference).takeUnretainedValue()
    return connection.performWrite(data, length)
}
#endif
