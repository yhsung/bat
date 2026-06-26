// BatShared/BatHelperProtocol.swift
import Foundation

@objc protocol BatHelperProtocol {
    func setChargeLimit(_ percent: UInt8, withReply reply: @escaping (NSError?) -> Void)
    func setDischargeMode(_ enabled: Bool, withReply reply: @escaping (NSError?) -> Void)
    func getHelperVersion(withReply reply: @escaping (Int) -> Void)
}
