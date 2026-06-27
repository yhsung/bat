// BatHelper/SMCHelper.swift
import Foundation
import IOKit

final class SMCHelper: NSObject, NSXPCListenerDelegate, BatHelperProtocol {
    private var conn: io_connect_t = IO_OBJECT_NULL

    override init() {
        super.init()
        let r = smc_open(&conn)
        if r != kIOReturnSuccess {
            NSLog("bat-helper: smc_open failed: %d", r)
        }
    }

    deinit {
        if conn != IO_OBJECT_NULL { smc_close(conn) }
    }

    // MARK: - NSXPCListenerDelegate

    func listener(_ listener: NSXPCListener,
                  shouldAcceptNewConnection c: NSXPCConnection) -> Bool {
        c.exportedInterface = NSXPCInterface(with: BatHelperProtocol.self)
        c.exportedObject = self
        c.resume()
        return true
    }

    // MARK: - BatHelperProtocol

    func setChargeLimit(_ percent: UInt8,
                        withReply reply: @escaping (NSError?) -> Void) {
        let clamped = max(20, min(100, percent))
        guard conn != IO_OBJECT_NULL else {
            reply(HelperError.smcOpenFailed.toNSError()); return
        }
        let r = smc_write_uint8(conn, SMC_KEY_CHARGE_LIMIT, clamped)
        if r == kIOReturnSuccess {
            NSLog("bat-helper: charge limit set to %d%%", clamped)
            reply(nil)
        } else {
            NSLog("bat-helper: smc_write BCLM failed: %d", r)
            reply(HelperError.writeDenied.toNSError())
        }
    }

    func setDischargeMode(_ enabled: Bool,
                          withReply reply: @escaping (NSError?) -> Void) {
        guard conn != IO_OBJECT_NULL else {
            reply(HelperError.smcOpenFailed.toNSError()); return
        }
        let value: UInt8 = enabled ? 1 : 0
        let r = smc_write_uint8(conn, SMC_KEY_CHARGE_INHIBIT, value)
        if r == kIOReturnSuccess {
            NSLog("bat-helper: discharge mode %@", enabled ? "ON" : "OFF")
            reply(nil)
        } else {
            NSLog("bat-helper: smc_write CH0B failed: %d", r)
            reply(HelperError.writeDenied.toNSError())
        }
    }

    func getHelperVersion(withReply reply: @escaping (Int) -> Void) {
        reply(1)
    }
}
