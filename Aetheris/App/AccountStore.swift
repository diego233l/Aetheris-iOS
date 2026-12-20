import Foundation
import AuthenticationServices
import CryptoKit
import Security
import UIKit

/// Sesión de la cuenta de cliente: OAuth 2.0 + PKCE con ASWebAuthenticationSession (la app no ve el correo ni el código),
/// tokens en el Llavero (solo este dispositivo) y datos del cliente con protección de archivos de iOS.
@MainActor
final class AccountStore: NSObject, ObservableObject {
    static let shared = AccountStore()

    @Published private(set) var session: AccountSession?
    @Published private(set) var customer: Customer?
    @Published private(set) var busy = false

    private var authSession: ASWebAuthenticationSession?
    private var refreshTask: Task<String?, Never>?

    private let cacheURL: URL = {
        let d = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("cuenta", isDirectory: true)
        try? FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
        var v = d; var r = URLResourceValues(); r.isExcludedFromBackup = true; try? v.setResourceValues(r)
        return d.appendingPathComponent("cliente.json")
    }()

    override init() {
        super.init()
        if let d = Keychain.read("sesion"), let s = try? JSONDecoder().decode(AccountSession.self, from: d) { session = s }
        if session != nil, let d = try? Data(contentsOf: cacheURL) { customer = try? JSONDecoder().decode(Customer.self, from: d) }
        if session == nil { try? FileManager.default.removeItem(at: cacheURL) }
        if session != nil { Task { await reload() } }
    }

    var signedIn: Bool { session != nil }

    private var anchor: AuthAnchor?

    private func makeAnchor() -> AuthAnchor {
        let w = UIApplication.shared.connectedScenes.compactMap { ($0 as? UIWindowScene)?.keyWindow }.first ?? UIWindow()
        let a = AuthAnchor(window: w); anchor = a; return a
    }

    // MARK: - Inicio y cierre de sesión

    func signIn() {
        guard !busy else { return }
        let verifier = Self.random(48), state = Self.random(24), nonce = Self.random(24)
        let challenge = Self.b64url(Data(SHA256.hash(data: Data(verifier.utf8))))
        let url = AccountConfig.authorizeURL(challenge: challenge, state: state, nonce: nonce)
        let s = ASWebAuthenticationSession(url: url, callbackURLScheme: AccountConfig.scheme) { [weak self] callback, error in
            Task { @MainActor in
                guard let self else { return }
                self.authSession = nil
                if let e = error as? ASWebAuthenticationSessionError, e.code == .canceledLogin { return }
                guard let callback, let code = AccountConfig.code(from: callback, expectedState: state) else {
                    Router.shared.show("No se ha podido iniciar sesión"); return
                }
                await self.exchange(code: code, verifier: verifier, nonce: nonce)
            }
        }
        s.presentationContextProvider = makeAnchor()
        s.prefersEphemeralWebBrowserSession = false // la sesión sirve también para el seguimiento de pedidos en Safari
        authSession = s
        s.start()
    }

    private func exchange(code: String, verifier: String, nonce: String) async {
        busy = true; defer { busy = false }
        do {
            let j = try await tokenRequest([("grant_type", "authorization_code"), ("client_id", AccountConfig.clientId),
                                            ("redirect_uri", AccountConfig.redirect), ("code", code), ("code_verifier", verifier)])
            guard let s = AccountSession.from(j, old: nil) else { throw URLError(.badServerResponse) }
            if !s.idToken.isEmpty, AccountConfig.nonce(ofIdToken: s.idToken) != nonce { throw URLError(.userAuthenticationRequired) }
            save(s)
            await reload()
            Router.shared.show("Sesión iniciada")
        } catch {
            Router.shared.show("No se ha podido iniciar sesión. Inténtalo de nuevo.")
        }
    }

    func signOut() {
        guard let s = session else { return }
        clearLocal()
        Router.shared.show("Has cerrado sesión")
        Task { try? await revoke(s.refresh) }
        if !s.idToken.isEmpty {
            // cierra también la sesión de Shopify en el navegador para que no vuelva a entrar sola
            let out = ASWebAuthenticationSession(url: AccountConfig.logoutURL(idToken: s.idToken), callbackURLScheme: AccountConfig.scheme) { [weak self] _, _ in
                Task { @MainActor in self?.authSession = nil }
            }
            out.presentationContextProvider = makeAnchor()
            authSession = out
            out.start()
        }
    }

    private func clearLocal() {
        session = nil; customer = nil
        Keychain.delete("sesion")
        try? FileManager.default.removeItem(at: cacheURL)
    }

    private func save(_ s: AccountSession) {
        session = s
        if let d = try? JSONEncoder().encode(s) { Keychain.write("sesion", d) }
    }

    // MARK: - Tokens

    private func accessToken() async -> String? {
        guard let s = session else { return nil }
        if s.expiresAt.timeIntervalSinceNow > 60 { return s.access }
        if let t = refreshTask { return await t.value }
        let t = Task<String?, Never> { @MainActor in
            defer { self.refreshTask = nil }
            do {
                let j = try await self.tokenRequest([("grant_type", "refresh_token"), ("client_id", AccountConfig.clientId), ("refresh_token", s.refresh)])
                guard let ns = AccountSession.from(j, old: s) else { return nil }
                self.save(ns); return ns.access
            } catch let e as HTTPError where e.code == 400 || e.code == 401 {
                self.clearLocal(); Router.shared.show("Tu sesión ha caducado. Vuelve a iniciar sesión."); return nil
            } catch { return nil }
        }
        refreshTask = t
        return await t.value
    }

    struct HTTPError: Error { let code: Int }

    private func tokenRequest(_ p: [(String, String)]) async throws -> [String: Any] {
        var r = URLRequest(url: AccountConfig.tokenURL, timeoutInterval: 20)
        r.httpMethod = "POST"
        r.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        r.httpBody = AccountConfig.formBody(p)
        let (d, resp) = try await URLSession.shared.data(for: r)
        let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
        guard (200..<300).contains(code), d.count < 256 * 1024 else { throw HTTPError(code: code) }
        return (try JSONSerialization.jsonObject(with: d) as? [String: Any]) ?? [:]
    }

    private func revoke(_ refresh: String) async throws {
        var r = URLRequest(url: AccountConfig.revokeURL, timeoutInterval: 10)
        r.httpMethod = "POST"
        r.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        r.httpBody = AccountConfig.formBody([("client_id", AccountConfig.clientId), ("token", refresh), ("token_type_hint", "refresh_token")])
        _ = try await URLSession.shared.data(for: r)
    }

    // MARK: - API de cuentas

    private func graphql(_ query: String, _ vars: [String: Any]? = nil) async throws -> [String: Any] {
        guard let token = await accessToken() else { throw HTTPError(code: 401) }
        var r = URLRequest(url: AccountConfig.graphql, timeoutInterval: 25)
        r.httpMethod = "POST"
        r.setValue("application/json", forHTTPHeaderField: "Content-Type")
        r.setValue(token, forHTTPHeaderField: "Authorization")
        var body: [String: Any] = ["query": query]
        if let vars { body["variables"] = vars }
        r.httpBody = try JSONSerialization.data(withJSONObject: body)
        let (d, resp) = try await URLSession.shared.data(for: r)
        let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
        if code == 401 { clearLocal(); Router.shared.show("Tu sesión ha caducado. Vuelve a iniciar sesión."); throw HTTPError(code: 401) }
        guard (200..<300).contains(code), d.count < 4 * 1024 * 1024,
              let j = try JSONSerialization.jsonObject(with: d) as? [String: Any], let data = j["data"] as? [String: Any] else { throw HTTPError(code: code) }
        return data
    }

    func reload() async {
        guard let d = try? await graphql(CustomerQuery.customer), let c = d["customer"] as? [String: Any] else { return }
        let parsed = CustomerQuery.parse(c)
        customer = parsed
        if let data = try? JSONEncoder().encode(parsed) { try? data.write(to: cacheURL, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication]) }
    }

    /// Devuelve nil si fue bien, o el mensaje para el usuario.
    private func mutate(_ q: String, _ vars: [String: Any], root: String) async -> String? {
        do {
            let d = try await graphql(q, vars)
            if let errs = (d[root] as? [String: Any])?["userErrors"] as? [[String: Any]], let first = errs.first {
                return (first["message"] as? String) ?? "No se ha podido guardar"
            }
            await reload(); return nil
        } catch { return "No se ha podido guardar. Revisa la conexión." }
    }

    func updateName(first: String, last: String) async -> String? {
        await mutate(CustomerQuery.updateName, ["i": ["firstName": String(first.prefix(100)), "lastName": String(last.prefix(100))]], root: "customerUpdate")
    }

    func save(address a: CustomerAddress, makeDefault: Bool) async -> String? {
        if a.id.isEmpty { return await mutate(CustomerQuery.createAddress, ["a": CustomerQuery.input(a), "d": makeDefault], root: "customerAddressCreate") }
        return await mutate(CustomerQuery.updateAddress, ["id": a.id, "a": CustomerQuery.input(a), "d": makeDefault], root: "customerAddressUpdate")
    }

    func delete(address id: String) async -> String? {
        await mutate(CustomerQuery.deleteAddress, ["id": id], root: "customerAddressDelete")
    }

    /// Borra la cuenta a través del servidor propio, que comprueba el token con Shopify antes de borrar.
    func deleteAccount() async -> String? {
        guard let token = await accessToken() else { return "Vuelve a iniciar sesión para eliminar la cuenta." }
        var r = URLRequest(url: AccountConfig.deleteURL, timeoutInterval: 30)
        r.httpMethod = "POST"
        r.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        r.setValue("application/json", forHTTPHeaderField: "Content-Type")
        r.httpBody = Data("{}".utf8)
        do {
            let (_, resp) = try await URLSession.shared.data(for: r)
            guard let code = (resp as? HTTPURLResponse)?.statusCode, (200..<300).contains(code) else {
                return "No se ha podido eliminar la cuenta ahora mismo. Inténtalo más tarde o escríbenos desde Contacto."
            }
            let refresh = session?.refresh
            clearLocal()
            if let refresh { Task { try? await revoke(refresh) } }
            Router.shared.show("Tu cuenta se ha eliminado")
            return nil
        } catch { return "No se ha podido eliminar la cuenta. Revisa la conexión." }
    }

    // MARK: - Utilidades

    private static func random(_ n: Int) -> String {
        var b = [UInt8](repeating: 0, count: n)
        _ = SecRandomCopyBytes(kSecRandomDefault, n, &b)
        return b64url(Data(b))
    }

    private static func b64url(_ d: Data) -> String {
        d.base64EncodedString().replacingOccurrences(of: "+", with: "-").replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: "=", with: "")
    }
}

/// Ventana sobre la que se presenta la hoja de inicio de sesión.
final class AuthAnchor: NSObject, ASWebAuthenticationPresentationContextProviding {
    let window: UIWindow
    init(window: UIWindow) { self.window = window }
    func presentationAnchor(for session: ASWebAuthenticationSession) -> ASPresentationAnchor { window }
}

/// Llavero de iOS: accesible solo con el iPhone desbloqueado al menos una vez y sin salir del dispositivo.
enum Keychain {
    private static let service = "es.byaetheris.moderna.cuenta"

    static func write(_ key: String, _ data: Data) {
        delete(key)
        let q: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service, kSecAttrAccount as String: key,
                                kSecValueData as String: data, kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly]
        SecItemAdd(q as CFDictionary, nil)
    }

    static func read(_ key: String) -> Data? {
        let q: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service, kSecAttrAccount as String: key,
                                kSecReturnData as String: true, kSecMatchLimit as String: kSecMatchLimitOne]
        var out: AnyObject?
        return SecItemCopyMatching(q as CFDictionary, &out) == errSecSuccess ? out as? Data : nil
    }

    static func delete(_ key: String) {
        let q: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service, kSecAttrAccount as String: key]
        SecItemDelete(q as CFDictionary)
    }
}
