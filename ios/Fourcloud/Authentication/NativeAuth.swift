import AuthenticationServices
import CryptoKit
import LocalAuthentication
import Security
import UIKit

enum SecureSession {
    private static let key = ["service": "app.fourcloud.mobile", "account": "session"]
    private static var query: [String: Any] {
        [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: key["service"]!,
         kSecAttrAccount as String: key["account"]!]
    }

    static func read() -> String? {
        var request = query
        request[kSecReturnData as String] = true
        request[kSecMatchLimit as String] = kSecMatchLimitOne
        var item: CFTypeRef?
        guard SecItemCopyMatching(request as CFDictionary, &item) == errSecSuccess, let bytes = item as? Data else { return nil }
        return String(data: bytes, encoding: .utf8)
    }

    static func write(_ token: String) throws {
        clear()
        var request = query
        request[kSecValueData as String] = Data(token.utf8)
        request[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        guard SecItemAdd(request as CFDictionary, nil) == errSecSuccess else {
            throw ServiceError.rejected(String(localized: "Could not save your secure session."))
        }
    }

    static func clear() { SecItemDelete(query as CFDictionary) }
}

struct LoginChallenge {
    let verifier: String
    let state: String
    var challenge: String { Self.base64(Data(SHA256.hash(data: Data(verifier.utf8)))) }

    init() throws {
        verifier = try Self.random()
        state = try Self.random()
    }

    private static func random() throws -> String {
        var bytes = Data(count: 32)
        let result = bytes.withUnsafeMutableBytes { pointer in SecRandomCopyBytes(kSecRandomDefault, 32, pointer.baseAddress!) }
        guard result == errSecSuccess else { throw ServiceError.invalidResponse }
        return base64(bytes)
    }

    private static func base64(_ bytes: Data) -> String {
        bytes.base64EncodedString().replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: "=", with: "")
    }

    func startURL(base: URL) throws -> URL {
        guard var url = URLComponents(url: base, resolvingAgainstBaseURL: false) else { throw ServiceError.invalidResponse }
        url.path = "/workspace/mobile-login"
        url.queryItems = [URLQueryItem(name: "challenge", value: challenge), URLQueryItem(name: "state", value: state)]
        guard let address = url.url else { throw ServiceError.invalidResponse }
        return address
    }

    func code(from url: URL) throws -> String {
        guard url.scheme == "fourcloud", url.host == "auth",
              let fields = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems,
              fields.filter({ $0.name == "state" }).map(\.value) == [state],
              fields.filter({ $0.name == "code" }).count == 1,
              let code = fields.first(where: { $0.name == "code" })?.value,
              code.range(of: "^[A-Za-z0-9_-]{43}$", options: .regularExpression) != nil
        else { throw ServiceError.invalidResponse }
        return code
    }
}

@MainActor
final class BrowserSignIn: NSObject, ASWebAuthenticationPresentationContextProviding {
    private var browser: ASWebAuthenticationSession?
    func authenticate() async throws -> NativeSession {
        let client = FourcloudAPI()
        let login = try LoginChallenge()
        let start = try login.startURL(base: client.baseURL)
        let callback: URL = try await withCheckedThrowingContinuation { continuation in
            let session = ASWebAuthenticationSession(url: start, callbackURLScheme: "fourcloud") { url, error in
                if let url { continuation.resume(returning: url) }
                else { continuation.resume(throwing: error ?? ServiceError.invalidResponse) }
            }
            session.presentationContextProvider = self
            session.prefersEphemeralWebBrowserSession = true
            browser = session
            if !session.start() { continuation.resume(throwing: ServiceError.invalidResponse) }
        }
        browser = nil
        return try await client.exchange(code: login.code(from: callback), verifier: login.verifier)
    }

    func presentationAnchor(for session: ASWebAuthenticationSession) -> ASPresentationAnchor {
        UIApplication.shared.connectedScenes.compactMap { ($0 as? UIWindowScene)?.keyWindow }.first ?? UIWindow()
    }
}

enum AppLock {
    static var available: Bool { LAContext().canEvaluatePolicy(.deviceOwnerAuthentication, error: nil) }
    static func unlock() async -> Bool {
        (try? await LAContext().evaluatePolicy(.deviceOwnerAuthentication, localizedReason: String(localized: "Unlock Fourcloud"))) == true
    }
}

enum ChatLink {
    static func conversation(_ url: URL) -> String? {
        guard let parts = URLComponents(url: url, resolvingAgainstBaseURL: false) else { return nil }
        let custom = parts.scheme == "fourcloud" && parts.host == "chat" && parts.path.isEmpty
        let website = parts.scheme == "https" && parts.host == "fourcloud.vercel.app" && parts.path == "/workspace"
        guard custom || website else { return nil }
        let key = custom ? "id" : "chat"
        let identifiers = parts.queryItems?.filter { $0.name == key }
        guard identifiers?.count == 1, let id = identifiers?.first?.value,
              id.range(of: "^[A-Za-z0-9_-]{1,64}$", options: .regularExpression) != nil else { return nil }
        return id
    }

    static func share(_ id: String) -> URL {
        var url = URLComponents(url: FourcloudAPI.origin, resolvingAgainstBaseURL: false)!
        url.path = "/workspace"
        url.queryItems = [URLQueryItem(name: "chat", value: id)]
        return url.url!
    }
}
