import Foundation

#if canImport(Darwin)
import Darwin
#elseif canImport(Glibc)
import Glibc
#endif

public protocol ProbeClock: Sendable {
    func nowNanos() -> Int64
}

/// The device monotonic clock. Never wall time: wall-clock changes and NTP
/// corrections must not make a duration negative or inflate a stage.
public struct SystemMonotonicClock: ProbeClock {
    public init() {}

    public func nowNanos() -> Int64 {
        var time = timespec()
        clock_gettime(CLOCK_MONOTONIC, &time)
        return Int64(time.tv_sec) * 1_000_000_000 + Int64(time.tv_nsec)
    }
}

func monotonicNanos() -> Int64 {
    var time = timespec()
    clock_gettime(CLOCK_MONOTONIC, &time)
    return Int64(time.tv_sec) * 1_000_000_000 + Int64(time.tv_nsec)
}
