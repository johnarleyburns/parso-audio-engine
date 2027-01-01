//
//  StreamReconnectPolicy.swift
//  Pure decisions for `CachingResourceLoader`: which failures are a connection
//  problem worth reconnecting for, and how long to wait before each attempt.
//
import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

public enum StreamReconnectPolicy {
    public static func isTransient(_ error: any Error) -> Bool {
        guard let code = (error as? URLError)?.code else { return false }
        switch code {
        case .networkConnectionLost, .timedOut, .notConnectedToInternet,
             .cannotConnectToHost, .cannotFindHost, .dnsLookupFailed,
             .secureConnectionFailed:
            return true
        default:
            return false
        }
    }

    public static func isTransient(statusCode: Int) -> Bool {
        statusCode == 408 || statusCode == 429 || (500...599).contains(statusCode)
    }

    /// The wait before the next attempt, or `nil` to give up.
    public static func delay(afterFailures failures: Int, delays: [TimeInterval],
                             hasReceivedBytes: Bool) -> TimeInterval? {
        let allowed = hasReceivedBytes ? delays.count : min(2, delays.count)
        return failures >= 0 && failures < allowed ? delays[failures] : nil
    }
}
