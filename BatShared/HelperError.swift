// BatShared/HelperError.swift
import Foundation

enum HelperError: Int, Error, Equatable {
    case smcOpenFailed = 1
    case keyNotFound   = 2
    case writeDenied   = 3

    private static let domain = "com.bat.helper"

    func toNSError() -> NSError {
        let message: String
        switch self {
        case .smcOpenFailed: message = "Failed to open SMC connection"
        case .keyNotFound:   message = "SMC key not found — may require macOS update"
        case .writeDenied:   message = "SMC write denied"
        }
        return NSError(domain: HelperError.domain, code: rawValue,
                       userInfo: [NSLocalizedDescriptionKey: message])
    }

    static func from(_ error: NSError?) -> HelperError? {
        guard let e = error, e.domain == domain else { return nil }
        return HelperError(rawValue: e.code)
    }
}
