// BatTests/HelperErrorTests.swift
import XCTest
@testable import bat

final class HelperErrorTests: XCTestCase {
    func test_toNSError_setsDomainAndCode() {
        let error = HelperError.smcOpenFailed.toNSError()
        XCTAssertEqual(error.domain, "com.bat.helper")
        XCTAssertEqual(error.code, 1)
    }

    func test_toNSError_setsLocalizedDescription() {
        let error = HelperError.keyNotFound.toNSError()
        XCTAssertFalse(error.localizedDescription.isEmpty)
    }

    func test_from_roundtripsSmcOpenFailed() {
        let nsError = HelperError.smcOpenFailed.toNSError()
        XCTAssertEqual(HelperError.from(nsError), .smcOpenFailed)
    }

    func test_from_roundtripsKeyNotFound() {
        let nsError = HelperError.keyNotFound.toNSError()
        XCTAssertEqual(HelperError.from(nsError), .keyNotFound)
    }

    func test_from_returnsNilForUnrelatedDomain() {
        let nsError = NSError(domain: "com.other", code: 1)
        XCTAssertNil(HelperError.from(nsError))
    }
}
