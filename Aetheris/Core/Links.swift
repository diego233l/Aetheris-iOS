import Foundation

/// Reglas de seguridad de enlaces (idénticas a las de Android tras las dos auditorías).
enum Links {
    /// Esquemas que una página o un texto de la tienda nunca deben poder abrir.
    static let blockedSchemes: Set<String> = ["file", "content", "javascript", "data", "blob", "about", "chrome",
                                              "android-app", "jar", "filesystem", "intent", "itms-services"]
    /// Esquemas que sí pueden abrirse fuera de la app.
    static let externalSchemes: Set<String> = ["mailto", "tel", "sms", "whatsapp", "instagram", "tiktok", "fb"]

    static let socialHosts = ["instagram.com", "facebook.com", "fb.com", "tiktok.com", "wa.me", "whatsapp.com", "youtube.com",
                              "youtu.be", "twitter.com", "x.com", "pinterest.com", "pinterest.es", "t.me"]

    /// Dominio exacto o subdominio (evita que "x.com" capture "dex.com").
    static func hostIs(_ host: String?, _ domain: String) -> Bool {
        guard let h = host?.lowercased(), !h.isEmpty else { return false }
        return h == domain || h.hasSuffix("." + domain)
    }

    static func isStore(_ u: URL?) -> Bool {
        guard let u, u.scheme?.lowercased() == "https" else { return false }
        return hostIs(u.host, "byaetheris.es")
    }

    static func isSocial(_ u: URL) -> Bool { socialHosts.contains { hostIs(u.host, $0) } }

    /// Dominios que se muestran dentro de la app: la tienda y la infraestructura de Shopify.
    static func isTrustedHost(_ u: URL) -> Bool {
        guard u.scheme?.lowercased() == "https" else { return false }
        return isStore(u) || hostIs(u.host, "shop.app") || hostIs(u.host, "shopify.com") ||
            hostIs(u.host, "shopifycs.com") || hostIs(u.host, "shopifycdn.com")
    }

    /// Páginas del pago, donde se protege la pantalla.
    static func isCheckout(_ u: URL?) -> Bool {
        guard let u else { return false }
        let h = u.host?.lowercased() ?? ""
        return u.path.contains("/checkouts") || hostIs(h, "shop.app") || h.hasSuffix(".shopify.com") ||
            h.hasSuffix(".shopifycs.com") || h.contains("paypal.") || h.contains("stripe.")
    }

    /// Página de confirmación de pedido de Shopify (solo en la tienda o en Shopify).
    static func isOrderConfirmation(_ u: URL?) -> Bool {
        guard let u, u.scheme?.lowercased() == "https" else { return false }
        let h = u.host?.lowercased() ?? ""
        guard isStore(u) || h.hasSuffix(".shopify.com") || hostIs(h, "shop.app") else { return false }
        return HTML.firstMatch("/checkouts/.+/thank[-_]you", in: u.path, group: 0) != nil ||
            HTML.firstMatch("/orders/[0-9a-f]{8,}", in: u.path, group: 0) != nil
    }

    /// Enlace de la portada/textos → URL absoluta segura, o nil. Solo rutas "/..." de la tienda o https completas.
    static func normalize(_ link: String?) -> URL? {
        guard let raw = link?.trimmingCharacters(in: .whitespacesAndNewlines), !raw.isEmpty else { return nil }
        if raw.hasPrefix("/") && !raw.hasPrefix("//") { return URL(string: BASE + raw) }
        if raw.lowercased().hasPrefix("https://") { return URL(string: raw) }
        return nil
    }

    enum Route: Equatable { case product(String), collection(String), web(URL) }

    /// Decide si un enlace se muestra en nativo (producto/colección) o en la web interna.
    static func route(_ link: String?) -> Route? {
        guard let u = normalize(link) else { return nil }
        if isStore(u) {
            if let h = HTML.firstMatch("^/products/([^/?#]+)", in: u.path) { return .product(HTML.urlDecode(h)) }
            if let h = HTML.firstMatch("^/collections/([^/?#]+)", in: u.path) { return .collection(HTML.urlDecode(h)) }
        }
        return .web(u)
    }

    enum Decision: Equatable { case allowInWebView, openExternally, block, nativeProduct(String) }

    /// Páginas de cuenta de cliente (registro / inicio de sesión) de la tienda o de Shopify.
    /// La app no ofrece cuentas: así no hay creación de cuenta dentro de ella (normas 5.1.1(v) de Apple y de Google Play).
    static func isAccountPage(_ u: URL) -> Bool {
        let h = u.host?.lowercased() ?? ""
        let p = u.path.lowercased()
        if isStore(u) && (p == "/account" || p.hasPrefix("/account/") || p.hasPrefix("/customer_authentication")) { return true }
        if hostIs(h, "accounts.shopify.com") || hostIs(h, "shop.app") && p.contains("/account") { return true }
        if h == "shopify.com" || h.hasSuffix(".shopify.com") { return p.contains("/account") || p.contains("/authentication") }
        return false
    }

    /// Qué hacer con una navegación dentro de la web interna.
    static func decide(_ u: URL, inCheckout: Bool) -> Decision {
        let s = u.scheme?.lowercased() ?? ""
        if s == "https" || s == "http" {
            if isAccountPage(u) { return .block }
            if isSocial(u) { return .openExternally }
            if s == "https", isStore(u), !inCheckout, let h = HTML.firstMatch("^/products/([^/?#]+)", in: u.path) {
                return .nativeProduct(HTML.urlDecode(h))
            }
            // Dentro de la app solo la tienda y Shopify; durante el pago, también pasarelas y bancos (3D Secure).
            // Cualquier otra web se abre en el navegador: la app no ofrece navegación libre por internet.
            if isTrustedHost(u) || (inCheckout && s == "https") { return .allowInWebView }
            return .openExternally
        }
        if s == "about" && u.absoluteString == "about:blank" { return .allowInWebView }
        if externalSchemes.contains(s) { return .openExternally }
        return .block
    }

    /// Identificador de producto que llega desde fuera (notificación): solo si es razonable.
    static func safeHandle(_ h: String?) -> String? {
        guard let h, (1...200).contains(h.count), !h.contains("/"), !h.contains("?"), !h.contains("#") else { return nil }
        return h
    }

    /// Enlace de carrito de Shopify → checkout normal de la tienda (Shop Pay sigue disponible dentro).
    static func checkoutURL(_ lines: [CartLine], discount: String?, prefill: [URLQueryItem] = []) -> URL? {
        guard !lines.isEmpty else { return nil }
        let items = lines.map { "\($0.variantId):\(min(99, max(1, $0.qty)))" }.joined(separator: ",")
        var c = URLComponents(string: "\(BASE)/cart/\(items)")!
        var q = [URLQueryItem(name: "skip_shop_pay", value: "true")]
        if let d = discount?.trimmingCharacters(in: .whitespaces), !d.isEmpty { q.append(URLQueryItem(name: "discount", value: d)) }
        c.queryItems = q + prefill
        // URLComponents no codifica "+" ni "&" dentro de valores: se hace a mano
        c.percentEncodedQuery = c.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B")
        return c.url
    }
}
