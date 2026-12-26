import Foundation
import UIKit
import Capacitor
import AuthenticationServices
import CryptoKit

@objc(CloudBridgePlugin)
public class CloudBridgePlugin: CAPPlugin, CAPBridgedPlugin,
    ASWebAuthenticationPresentationContextProviding,
    ASAuthorizationControllerDelegate,
    ASAuthorizationControllerPresentationContextProviding {

    public let identifier = "CloudBridgePlugin"
    public let jsName = "CloudBridge"
    public let pluginMethods: [CAPPluginMethod] = [
        CAPPluginMethod(name: "readBackup", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "writeBackup", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "openAuthUrl", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "signInWithApple", returnType: CAPPluginReturnPromise)
    ]

    private var webAuthSession: ASWebAuthenticationSession?
    private var appleAuthCall: CAPPluginCall?

    private func backupFileURL() throws -> URL {
        let base = try FileManager.default.url(
            for: .applicationSupportDirectory,
            in: .userDomainMask,
            appropriateFor: nil,
            create: true
        )
        let dir = base.appendingPathComponent("PixelHunt", isDirectory: true)
        if !FileManager.default.fileExists(atPath: dir.path) {
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        }
        return dir.appendingPathComponent("save_backup.json", isDirectory: false)
    }

    @objc public func readBackup(_ call: CAPPluginCall) {
        do {
            let url = try backupFileURL()
            if !FileManager.default.fileExists(atPath: url.path) {
                call.resolve(["raw": NSNull()])
                return
            }
            let raw = try String(contentsOf: url, encoding: .utf8)
            call.resolve(["raw": raw])
        } catch {
            call.reject("Failed to read backup: \(error.localizedDescription)")
        }
    }

    @objc public func writeBackup(_ call: CAPPluginCall) {
        guard let raw = call.getString("raw") else {
            call.reject("Missing raw payload")
            return
        }
        do {
            let url = try backupFileURL()
            guard let data = raw.data(using: .utf8) else {
                call.reject("Invalid UTF-8 payload")
                return
            }
            try data.write(to: url, options: .atomic)
            call.resolve(["ok": true])
        } catch {
            call.reject("Failed to write backup: \(error.localizedDescription)")
        }
    }

    @objc public func openAuthUrl(_ call: CAPPluginCall) {
        guard let urlStr = call.getString("url"), let authURL = URL(string: urlStr) else {
            call.reject("Invalid auth URL")
            return
        }
        let callbackScheme = call.getString("callbackScheme") ?? "com.cachebrands.pixelhunt"

        DispatchQueue.main.async {
            let session = ASWebAuthenticationSession(
                url: authURL,
                callbackURLScheme: callbackScheme
            ) { [weak self] callbackURL, error in
                self?.webAuthSession = nil
                if let err = error as? ASWebAuthenticationSessionError,
                   err.code == .canceledLogin {
                    call.resolve(["canceled": true])
                    return
                }
                if let err = error {
                    call.reject("Auth session failed: \(err.localizedDescription)")
                    return
                }
                guard let cb = callbackURL else {
                    call.reject("Missing callback URL")
                    return
                }
                call.resolve(["url": cb.absoluteString])
            }
            session.presentationContextProvider = self
            session.prefersEphemeralWebBrowserSession = false
            self.webAuthSession = session
            if !session.start() {
                self.webAuthSession = nil
                call.reject("Could not start authentication session")
            }
        }
    }

    @objc public func signInWithApple(_ call: CAPPluginCall) {
        let rawNonce = call.getString("nonce") ?? ""
        DispatchQueue.main.async {
            let provider = ASAuthorizationAppleIDProvider()
            let request = provider.createRequest()
            request.requestedScopes = [.fullName, .email]
            if !rawNonce.isEmpty {
                let digest = SHA256.hash(data: Data(rawNonce.utf8))
                request.nonce = digest.map { String(format: "%02x", $0) }.joined()
            }
            self.appleAuthCall = call
            let controller = ASAuthorizationController(authorizationRequests: [request])
            controller.delegate = self
            controller.presentationContextProvider = self
            controller.performRequests()
        }
    }

    public func presentationAnchor(for session: ASWebAuthenticationSession) -> ASPresentationAnchor {
        return activeWindow()
    }

    public func presentationAnchor(for controller: ASAuthorizationController) -> ASPresentationAnchor {
        return activeWindow()
    }

    private func activeWindow() -> UIWindow {
        if let win = bridge?.viewController?.view.window {
            return win
        }
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        if let win = scenes.flatMap({ $0.windows }).first(where: { $0.isKeyWindow }) {
            return win
        }
        return UIWindow()
    }

    public func authorizationController(
        controller: ASAuthorizationController,
        didCompleteWithAuthorization authorization: ASAuthorization
    ) {
        guard let call = appleAuthCall else { return }
        appleAuthCall = nil
        guard let credential = authorization.credential as? ASAuthorizationAppleIDCredential,
              let tokenData = credential.identityToken,
              let identityToken = String(data: tokenData, encoding: .utf8) else {
            call.reject("Missing Apple identity token")
            return
        }
        var result: [String: Any] = [
            "identityToken": identityToken,
            "user": credential.user
        ]
        if let codeData = credential.authorizationCode,
           let authCode = String(data: codeData, encoding: .utf8) {
            result["authorizationCode"] = authCode
        }
        if let email = credential.email {
            result["email"] = email
        }
        if let fullName = credential.fullName {
            let formatted = PersonNameComponentsFormatter().string(from: fullName).trimmingCharacters(in: .whitespacesAndNewlines)
            if !formatted.isEmpty {
                result["fullName"] = formatted
            }
        }
        call.resolve(result)
    }

    public func authorizationController(
        controller: ASAuthorizationController,
        didCompleteWithError error: Error
    ) {
        guard let call = appleAuthCall else { return }
        appleAuthCall = nil
        if let authError = error as? ASAuthorizationError, authError.code == .canceled {
            call.resolve(["canceled": true])
            return
        }
        call.reject("Sign in with Apple failed: \(error.localizedDescription)")
    }
}
