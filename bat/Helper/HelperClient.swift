// bat/Helper/HelperClient.swift
import Foundation
import ServiceManagement

final class HelperClient: ObservableObject {
    @Published var lastError: String?
    @Published var isConnected = false

    private var connection: NSXPCConnection?

    static let bundledHelperVersion = 1

    // MARK: - Connection lifecycle

    func connect() {
        let c = NSXPCConnection(machServiceName: "com.bat.helper",
                                options: .privileged)
        c.remoteObjectInterface = NSXPCInterface(with: BatHelperProtocol.self)
        c.invalidationHandler = { [weak self] in
            DispatchQueue.main.async {
                self?.connection = nil
                self?.isConnected = false
                self?.lastError = "Helper connection lost — reinstall helper"
            }
        }
        c.interruptionHandler = { [weak self] in
            DispatchQueue.main.async { self?.isConnected = false }
        }
        c.resume()
        connection = c
        DispatchQueue.main.async {
            self.isConnected = true
            self.clearError()
        }
    }

    func installHelper() {
        var authRef: AuthorizationRef?
        var item = AuthorizationItem(
            name: kSMRightBlessPrivilegedHelper,
            valueLength: 0, value: nil, flags: 0)
        var rights = AuthorizationRights(count: 1, items: &item)
        let flags: AuthorizationFlags = [.interactionAllowed, .extendRights, .preAuthorize]

        guard AuthorizationCreate(&rights, nil, flags, &authRef) == errAuthorizationSuccess,
              let auth = authRef else {
            setError("Authorization failed")
            return
        }
        defer { AuthorizationFree(auth, []) }

        var cfError: Unmanaged<CFError>?
        guard SMJobBless(kSMDomainSystemLaunchd,
                         "com.bat.helper" as CFString,
                         auth, &cfError) else {
            let msg = cfError?.takeRetainedValue().localizedDescription
                      ?? "Failed to install helper"
            setError(msg)
            return
        }

        connect()
    }

    func checkAndUpdateIfNeeded() {
        proxy?.getHelperVersion { [weak self] installed in
            guard let self = self else { return }
            if installed < HelperClient.bundledHelperVersion {
                DispatchQueue.main.async {
                    self.installHelper()
                }
            }
        }
    }

    // MARK: - BatHelperProtocol forwarding

    func setChargeLimit(_ percent: UInt8) {
        proxy?.setChargeLimit(percent) { [weak self] error in
            DispatchQueue.main.async {
                if let e = error {
                    self?.setError(e.localizedDescription)
                } else {
                    self?.clearError()
                }
            }
        }
    }

    func setDischargeMode(_ enabled: Bool) {
        proxy?.setDischargeMode(enabled) { [weak self] error in
            DispatchQueue.main.async {
                if let e = error {
                    self?.setError(e.localizedDescription)
                } else {
                    self?.clearError()
                }
            }
        }
    }

    // MARK: - Private

    private var proxy: BatHelperProtocol? {
        connection?.remoteObjectProxyWithErrorHandler { [weak self] error in
            DispatchQueue.main.async {
                self?.setError(error.localizedDescription)
            }
        } as? BatHelperProtocol
    }

    private func setError(_ message: String) { lastError = message }
    private func clearError() { lastError = nil }
}
