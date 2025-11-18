import Foundation

struct HTTPResponseHead: Equatable {
    var version: String
    var code: Int
    var contentLength: Int64?
    var chunked: Bool
    var hasBody: Bool
    var location: String?
}

struct FinalHead {
    var response: HTTPResponseHead
    var interimCount: Int
}

final class BufferedConnection {
    private let connection: any ProbeConnection
    private var buffer = Data()
    private var firstByteReported = false
    private let onFirstByte: () -> Void

    init(connection: any ProbeConnection, onFirstByte: @escaping () -> Void) {
        self.connection = connection
        self.onFirstByte = onFirstByte
    }

    func readFinalResponseHead(config: ProbeConfig, timeout: () -> Int) throws -> FinalHead {
        var interim = 0
        while true {
            let response = try readResponseHead(config: config, timeout: timeout)
            if !(100...199).contains(response.code) {
                return FinalHead(response: response, interimCount: interim)
            }
            if response.code == 101 {
                throw HTTPProtocolError(message: "Unexpected 101 Switching Protocols")
            }
            if interim >= config.maxInterimResponses {
                throw HTTPProtocolError(message: "Too many interim 1xx responses")
            }
            interim += 1
        }
    }

    func readBody(_ response: HTTPResponseHead, limit: Int, timeout: () -> Int) throws -> Int64 {
        let declared = response.contentLength
        if let declared, response.hasBody, declared > Int64(limit) {
            throw BodyLimitError(contentLength: declared)
        }
        if !response.hasBody { return 0 }
        if response.chunked {
            return try readChunks(limit: limit, timeout: timeout)
        }
        if let declared {
            return try readExactly(declared, limit: limit, timeout: timeout)
        }
        return try readUntilEOF(limit: limit, timeout: timeout)
    }

    private func readResponseHead(config: ProbeConfig, timeout: () -> Int) throws -> HTTPResponseHead {
        let text = try readHead(limit: config.maxHeaderBytes, timeout: timeout)
        return try Self.parseHead(text)
    }

    private func readHead(limit: Int, timeout: () -> Int) throws -> String {
        let separator = Data([13, 10, 13, 10])
        while true {
            if let range = buffer.range(of: separator) {
                let head = Data(buffer[buffer.startIndex..<range.lowerBound])
                buffer.removeSubrange(buffer.startIndex..<range.upperBound)
                guard let text = String(data: head, encoding: .isoLatin1) else {
                    throw HTTPProtocolError(message: "Invalid HTTP response headers")
                }
                return text
            }
            if buffer.count >= limit {
                throw HTTPProtocolError(message: "HTTP response headers exceed limit")
            }
            let request = min(16 * 1_024, limit - buffer.count)
            guard let chunk = try connection.read(maxLength: request, timeoutMillis: timeout()) else {
                throw ProbeEOFError()
            }
            if !chunk.isEmpty, !firstByteReported {
                firstByteReported = true
                onFirstByte()
            }
            buffer.append(chunk)
        }
    }

    private func readExactly(_ count: Int64, limit: Int, timeout: () -> Int) throws -> Int64 {
        var remaining = count
        var total: Int64 = 0
        while remaining > 0 {
            if !buffer.isEmpty {
                let take = Int(min(Int64(buffer.count), remaining))
                buffer.removeFirst(take)
                remaining -= Int64(take)
                total += Int64(take)
            } else {
                let request = Int(min(Int64(64 * 1_024), remaining))
                guard let chunk = try connection.read(maxLength: request, timeoutMillis: timeout()) else {
                    throw ProbeEOFError()
                }
                if chunk.isEmpty { continue }
                remaining -= Int64(chunk.count)
                total += Int64(chunk.count)
            }
            if total > Int64(limit) {
                throw BodyLimitError(contentLength: nil)
            }
        }
        return total
    }

    private func readUntilEOF(limit: Int, timeout: () -> Int) throws -> Int64 {
        var total: Int64 = 0
        while true {
            guard let chunk = try connection.read(maxLength: 64 * 1_024, timeoutMillis: timeout()) else {
                return total
            }
            if chunk.isEmpty { continue }
            total += Int64(chunk.count)
            if total > Int64(limit) {
                throw BodyLimitError(contentLength: nil)
            }
        }
    }

    private func readChunks(limit: Int, timeout: () -> Int) throws -> Int64 {
        var total: Int64 = 0
        while true {
            let line = try readAsciiLine(timeout: timeout)
            let lengthText = line.split(separator: ";", maxSplits: 1).first.map(String.init) ?? ""
            guard let length = Int64(lengthText.trimmingCharacters(in: .whitespaces), radix: 16) else {
                throw HTTPProtocolError(message: "Invalid chunk length")
            }
            if length < 0 { throw HTTPProtocolError(message: "Negative chunk length") }
            if length == 0 {
                while try !readAsciiLine(timeout: timeout).isEmpty {}
                return total
            }
            if total + length > Int64(limit) {
                throw BodyLimitError(contentLength: nil)
            }
            total += try readExactly(length, limit: limit, timeout: timeout)
            let carriageReturn = try readByte(timeout: timeout)
            let newline = try readByte(timeout: timeout)
            if carriageReturn != 13 || newline != 10 {
                throw HTTPProtocolError(message: "Missing chunk terminator")
            }
            if total > Int64(limit) {
                throw BodyLimitError(contentLength: nil)
            }
        }
    }

    private func readByte(timeout: () -> Int) throws -> UInt8 {
        if buffer.isEmpty {
            guard let chunk = try connection.read(maxLength: 1, timeoutMillis: timeout()) else {
                throw ProbeEOFError()
            }
            buffer.append(chunk)
        }
        return buffer.removeFirst()
    }

    private func readAsciiLine(timeout: () -> Int) throws -> String {
        var line = Data()
        while line.count < 8_192 {
            let byte = try readByte(timeout: timeout)
            line.append(byte)
            if byte == 10 {
                guard line.count >= 2, line[line.count - 2] == 13 else {
                    throw HTTPProtocolError(message: "Invalid line ending")
                }
                let payload = line[line.startIndex..<(line.count - 2)]
                guard let text = String(data: Data(payload), encoding: .ascii) else {
                    throw HTTPProtocolError(message: "Invalid chunk metadata")
                }
                return text
            }
        }
        throw HTTPProtocolError(message: "Chunk metadata exceeds limit")
    }

    static func parseHead(_ text: String) throws -> HTTPResponseHead {
        let lines = text.components(separatedBy: "\r\n")
        let statusLine = lines.first ?? ""

        guard statusLine.hasPrefix("HTTP/") else {
            throw HTTPProtocolError(message: "Invalid HTTP status line")
        }
        let afterPrefix = statusLine.index(statusLine.startIndex, offsetBy: 5)
        guard let firstSpace = statusLine[afterPrefix...].firstIndex(of: " ") else {
            throw HTTPProtocolError(message: "Invalid HTTP status line")
        }
        let version = String(statusLine[afterPrefix..<firstSpace])
        guard version == "1.0" || version == "1.1" else {
            throw HTTPProtocolError(message: "Invalid HTTP status line")
        }

        let codeStart = statusLine.index(after: firstSpace)
        guard statusLine.distance(from: codeStart, to: statusLine.endIndex) >= 3 else {
            throw HTTPProtocolError(message: "Invalid HTTP status line")
        }
        let codeEnd = statusLine.index(codeStart, offsetBy: 3)
        let codeText = String(statusLine[codeStart..<codeEnd])
        guard codeText.count == 3, codeText.allSatisfy(\.isNumber), let code = Int(codeText) else {
            throw HTTPProtocolError(message: "Invalid HTTP status line")
        }
        if codeEnd != statusLine.endIndex {
            guard statusLine[codeEnd] == " " else {
                throw HTTPProtocolError(message: "Invalid HTTP status line")
            }
        }

        var contentLengths = Set<Int64>()
        var chunked = false
        var location: String?
        for line in lines.dropFirst() where !line.isEmpty {
            guard let separator = line.firstIndex(of: ":") else {
                throw HTTPProtocolError(message: "Invalid header")
            }
            if separator == line.startIndex || line.first?.isWhitespace == true {
                throw HTTPProtocolError(message: "Invalid header")
            }
            let name = String(line[line.startIndex..<separator])
            let value = String(line[line.index(after: separator)...])
                .trimmingCharacters(in: .whitespaces)
            if name.caseInsensitiveCompare("content-length") == .orderedSame {
                guard let parsed = Int64(value), parsed >= 0 else {
                    throw HTTPProtocolError(message: "Invalid Content-Length")
                }
                contentLengths.insert(parsed)
            } else if name.caseInsensitiveCompare("transfer-encoding") == .orderedSame {
                let codings = value.split(separator: ",").map {
                    $0.trimmingCharacters(in: .whitespaces).lowercased()
                }
                guard codings == ["chunked"] else {
                    throw HTTPProtocolError(message: "Unsupported Transfer-Encoding")
                }
                chunked = true
            } else if name.caseInsensitiveCompare("location") == .orderedSame && location == nil {
                location = value
            }
        }

        if chunked && !contentLengths.isEmpty {
            throw HTTPProtocolError(message: "Ambiguous message framing")
        }
        if contentLengths.count > 1 {
            throw HTTPProtocolError(message: "Conflicting Content-Length")
        }
        return HTTPResponseHead(
            version: version,
            code: code,
            contentLength: contentLengths.first,
            chunked: chunked,
            hasBody: !(100...199).contains(code) && code != 204 && code != 304,
            location: location
        )
    }
}
