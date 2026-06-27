// BatIntegrationTests/XPCRoundTripTests.swift
import XCTest
@testable import bat

// These tests require the helper to be installed:
//   1. Build BatHelper in Xcode
//   2. Run bat once and click "Reinstall Helper" to install via SMJobBless
// Skip in CI: set env var SKIP_INTEGRATION=1
final class XPCRoundTripTests: XCTestCase {
    var client: HelperClient!

    override func setUpWithError() throws {
        try XCTSkipIf(ProcessInfo.processInfo.environment["SKIP_INTEGRATION"] == "1",
                      "Integration tests skipped in CI")
        client = HelperClient()
        client.connect()
        Thread.sleep(forTimeInterval: 0.5)  // let XPC connection establish
    }

    func test_getHelperVersion_returnsOne() {
        let exp = expectation(description: "version received")
        // Access proxy directly for this test
        let connection = NSXPCConnection(machServiceName: "com.bat.helper",
                                         options: .privileged)
        connection.remoteObjectInterface = NSXPCInterface(with: BatHelperProtocol.self)
        connection.resume()
        let proxy = connection.remoteObjectProxyWithErrorHandler { error in
            XCTFail("XPC error: \(error)")
            exp.fulfill()
        } as? BatHelperProtocol

        proxy?.getHelperVersion { version in
            XCTAssertEqual(version, 1)
            exp.fulfill()
        }
        wait(for: [exp], timeout: 5)
        connection.invalidate()
    }

    func test_setChargeLimit_returnsNoError() {
        let exp = expectation(description: "setChargeLimit replied")
        let connection = NSXPCConnection(machServiceName: "com.bat.helper",
                                         options: .privileged)
        connection.remoteObjectInterface = NSXPCInterface(with: BatHelperProtocol.self)
        connection.resume()
        let proxy = connection.remoteObjectProxy as? BatHelperProtocol

        proxy?.setChargeLimit(80) { error in
            XCTAssertNil(error, "Expected no error, got: \(error?.localizedDescription ?? "")")
            exp.fulfill()
        }
        wait(for: [exp], timeout: 5)
        connection.invalidate()
    }
}
