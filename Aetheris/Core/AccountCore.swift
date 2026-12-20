import Foundation

/// Cuenta de cliente de Shopify (Customer Account API): datos, consultas y utilidades sin dependencias de UIKit.
enum AccountConfig {
    static let shopId = "96544686467"
    static let clientId = "921959e7-7335-45eb-bee5-2cc5341824a1"
    static let scheme = "shop.\(shopId).app"
    static let redirect = "\(scheme)://callback"
    static let authBase = "https://shopify.com/authentication/\(shopId)"
    static let graphql = URL(string: "https://shopify.com/\(shopId)/account/customer/api/2026-10/graphql")!
    static let tokenURL = URL(string: "\(authBase)/oauth/token")!
    static let revokeURL = URL(string: "\(authBase)/oauth/revoke")!
    /// Servidor propio que borra la cuenta con la Admin API (la clave de administrador nunca va en la app).
    static let deleteURL = URL(string: "https://aetheris-cuentas.byaetheris.workers.dev/eliminar")!

    static func authorizeURL(challenge: String, state: String, nonce: String) -> URL {
        var c = URLComponents(string: "\(authBase)/oauth/authorize")!
        c.queryItems = [
            URLQueryItem(name: "scope", value: "openid email customer-account-api:full"),
            URLQueryItem(name: "client_id", value: clientId),
            URLQueryItem(name: "response_type", value: "code"),
            URLQueryItem(name: "redirect_uri", value: redirect),
            URLQueryItem(name: "state", value: state),
            URLQueryItem(name: "nonce", value: nonce),
            URLQueryItem(name: "code_challenge", value: challenge),
            URLQueryItem(name: "code_challenge_method", value: "S256"),
            URLQueryItem(name: "locale", value: "es"),
        ]
        return c.url!
    }

    static func logoutURL(idToken: String) -> URL {
        var c = URLComponents(string: "\(authBase)/logout")!
        c.queryItems = [URLQueryItem(name: "id_token_hint", value: idToken), URLQueryItem(name: "post_logout_redirect_uri", value: redirect)]
        return c.url!
    }

    /// Valida la vuelta del navegador: esquema y host exactos, state igual al enviado. Devuelve el código.
    static func code(from url: URL, expectedState: String?) -> String? {
        guard url.scheme == scheme, url.host == "callback",
              let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems,
              let expectedState, items.first(where: { $0.name == "state" })?.value == expectedState,
              let code = items.first(where: { $0.name == "code" })?.value, !code.isEmpty, code.count <= 2048 else { return nil }
        return code
    }

    static func formBody(_ p: [(String, String)]) -> Data {
        var allowed = CharacterSet.alphanumerics; allowed.insert(charactersIn: "-._~")
        return p.map { "\($0.0.addingPercentEncoding(withAllowedCharacters: allowed)!)=\($0.1.addingPercentEncoding(withAllowedCharacters: allowed)!)" }
            .joined(separator: "&").data(using: .utf8)!
    }

    /// Lee el `nonce` del id_token (sin verificar la firma: el token llega por TLS directo de Shopify).
    static func nonce(ofIdToken t: String) -> String? {
        let parts = t.split(separator: ".")
        guard parts.count >= 2 else { return nil }
        var b = String(parts[1]).replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
        while b.count % 4 != 0 { b += "=" }
        guard let d = Data(base64Encoded: b), let j = try? JSONSerialization.jsonObject(with: d) as? [String: Any] else { return nil }
        return j["nonce"] as? String
    }
}

struct AccountSession: Codable, Equatable {
    var access: String
    var refresh: String
    var expiresAt: Date
    var idToken: String

    static func from(_ j: [String: Any], old: AccountSession?) -> AccountSession? {
        guard let access = j["access_token"] as? String, !access.isEmpty else { return nil }
        let exp = min(max((j["expires_in"] as? Double) ?? 3600, 60), 86_400 * 30)
        return AccountSession(access: access, refresh: (j["refresh_token"] as? String) ?? old?.refresh ?? "",
                              expiresAt: Date().addingTimeInterval(exp), idToken: (j["id_token"] as? String) ?? old?.idToken ?? "")
    }
}

struct Money: Codable, Hashable { var amount: Double; var currency: String
    var text: String { currency == "EUR" ? euros(amount) : String(format: "%.2f %@", amount, currency) }
}

struct CustomerAddress: Codable, Hashable, Identifiable {
    var id: String
    var firstName = "", lastName = "", address1 = "", address2 = "", city = "", zip = "", zoneCode = "", province = ""
    var countryCode = "ES", country = "España", phone = ""
    var formatted: [String] = []
}

struct OrderLineItem: Codable, Hashable { var name: String; var variant: String; var qty: Int; var image: String?; var total: Money? }

struct CustomerOrder: Codable, Hashable, Identifiable {
    var id: String
    var name: String
    var date: String
    var financial: String
    var fulfillment: String
    var cancelled: Bool
    var statusURL: String
    var total: Money
    var subtotal: Money?
    var shipping: Money?
    var lines: [OrderLineItem]
    var shippingAddress: [String]

    /// Estado del pedido en palabras y si es "bueno" (verde), "alerta" (rojo) o normal.
    var status: (text: String, tone: Int) {
        if cancelled { return ("Cancelado", 2) }
        if financial == "REFUNDED" { return ("Reembolsado", 0) }
        if financial == "PENDING" { return ("Pago pendiente", 2) }
        switch fulfillment {
        case "FULFILLED": return ("Enviado", 1)
        case "PARTIALLY_FULFILLED": return ("Enviado en parte", 0)
        case "ON_HOLD": return ("En espera", 0)
        default: return ("En preparación", 0)
        }
    }

    var dateText: String {
        let f = ISO8601DateFormatter()
        guard let d = f.date(from: date) else { return String(date.prefix(10)) }
        let o = DateFormatter(); o.locale = Locale(identifier: "es_ES"); o.dateFormat = "d MMM yyyy"
        return o.string(from: d)
    }
}

struct Customer: Codable, Hashable {
    var firstName: String
    var lastName: String
    var displayName: String
    var email: String
    var phone: String
    var defaultAddressId: String?
    var addresses: [CustomerAddress]
    var orders: [CustomerOrder]

    var fullName: String {
        let n = [firstName, lastName].filter { !$0.isEmpty }.joined(separator: " ")
        return n.isEmpty ? displayName : n
    }
    var defaultAddress: CustomerAddress? { addresses.first { $0.id == defaultAddressId } }

    /// Campos para rellenar el pago con el correo y la dirección principal.
    var checkoutPrefill: [URLQueryItem] {
        var q: [URLQueryItem] = []
        func add(_ k: String, _ v: String) { if !v.trimmingCharacters(in: .whitespaces).isEmpty { q.append(URLQueryItem(name: k, value: v)) } }
        add("checkout[email]", email)
        if let a = defaultAddress {
            add("checkout[shipping_address][first_name]", a.firstName)
            add("checkout[shipping_address][last_name]", a.lastName)
            add("checkout[shipping_address][address1]", a.address1)
            add("checkout[shipping_address][address2]", a.address2)
            add("checkout[shipping_address][city]", a.city)
            add("checkout[shipping_address][zip]", a.zip)
            add("checkout[shipping_address][country]", a.countryCode)
            add("checkout[shipping_address][province]", a.zoneCode)
            add("checkout[shipping_address][phone]", a.phone)
        }
        return q
    }
}

enum CustomerQuery {
    static let customer = """
    query {
      customer {
        firstName lastName displayName
        emailAddress { emailAddress }
        phoneNumber { phoneNumber }
        defaultAddress { id }
        addresses(first: 20) { nodes { id firstName lastName address1 address2 city zip zoneCode province countryCode country phoneNumber formatted(withName: true) } }
        orders(first: 30, sortKey: PROCESSED_AT, reverse: true) {
          nodes {
            id name processedAt financialStatus fulfillmentStatus cancelledAt statusPageUrl
            totalPrice { amount currencyCode } subtotal { amount currencyCode } totalShipping { amount currencyCode }
            shippingAddress { formatted(withName: true) }
            lineItems(first: 30) { nodes { name variantTitle quantity image { url } totalPrice { amount currencyCode } } }
          }
        }
      }
    }
    """
    static let updateName = "mutation($i: CustomerUpdateInput!) { customerUpdate(input: $i) { userErrors { message } } }"
    static let createAddress = "mutation($a: CustomerAddressInput!, $d: Boolean) { customerAddressCreate(address: $a, defaultAddress: $d) { userErrors { message } } }"
    static let updateAddress = "mutation($id: ID!, $a: CustomerAddressInput, $d: Boolean) { customerAddressUpdate(addressId: $id, address: $a, defaultAddress: $d) { userErrors { message } } }"
    static let deleteAddress = "mutation($id: ID!) { customerAddressDelete(addressId: $id) { userErrors { message } } }"

    static func input(_ a: CustomerAddress) -> [String: Any] {
        func t(_ s: String) -> String { s.trimmingCharacters(in: .whitespacesAndNewlines) }
        return ["firstName": t(a.firstName), "lastName": t(a.lastName), "address1": t(a.address1), "address2": t(a.address2),
                "city": t(a.city), "zip": t(a.zip), "territoryCode": a.countryCode.isEmpty ? "ES" : a.countryCode,
                "zoneCode": a.zoneCode, "phoneNumber": t(a.phone)]
    }

    private static func s(_ o: [String: Any]?, _ k: String) -> String { (o?[k] as? String) ?? "" }
    private static func money(_ o: Any?) -> Money? {
        guard let m = o as? [String: Any] else { return nil }
        return Money(amount: Double(s(m, "amount")) ?? 0, currency: (m["currencyCode"] as? String) ?? "EUR")
    }
    private static func nodes(_ o: Any?) -> [[String: Any]] { ((o as? [String: Any])?["nodes"] as? [[String: Any]]) ?? [] }

    static func parse(_ c: [String: Any]) -> Customer {
        let addresses = nodes(c["addresses"]).map { o in
            CustomerAddress(id: s(o, "id"), firstName: s(o, "firstName"), lastName: s(o, "lastName"), address1: s(o, "address1"),
                            address2: s(o, "address2"), city: s(o, "city"), zip: s(o, "zip"), zoneCode: s(o, "zoneCode"),
                            province: s(o, "province"), countryCode: s(o, "countryCode"), country: s(o, "country"),
                            phone: s(o, "phoneNumber"), formatted: (o["formatted"] as? [String]) ?? [])
        }
        let orders = nodes(c["orders"]).map { o in
            CustomerOrder(
                id: s(o, "id"), name: s(o, "name"), date: s(o, "processedAt"), financial: s(o, "financialStatus"),
                fulfillment: s(o, "fulfillmentStatus"), cancelled: !(o["cancelledAt"] is NSNull || o["cancelledAt"] == nil),
                statusURL: s(o, "statusPageUrl"), total: money(o["totalPrice"]) ?? Money(amount: 0, currency: "EUR"),
                subtotal: money(o["subtotal"]), shipping: money(o["totalShipping"]),
                lines: nodes(o["lineItems"]).map { l in
                    let img = s(l["image"] as? [String: Any], "url")
                    return OrderLineItem(name: s(l, "name"), variant: s(l, "variantTitle"), qty: (l["quantity"] as? Int) ?? 0,
                                         image: img.hasPrefix("https://") ? img : nil, total: money(l["totalPrice"]))
                },
                shippingAddress: ((o["shippingAddress"] as? [String: Any])?["formatted"] as? [String]) ?? [])
        }
        let def = s(c["defaultAddress"] as? [String: Any], "id")
        return Customer(firstName: s(c, "firstName"), lastName: s(c, "lastName"), displayName: s(c, "displayName"),
                        email: s(c["emailAddress"] as? [String: Any], "emailAddress"),
                        phone: s(c["phoneNumber"] as? [String: Any], "phoneNumber"),
                        defaultAddressId: def.isEmpty ? nil : def, addresses: addresses, orders: orders)
    }
}

/// Provincias de España con su código de Shopify.
let provincias: [(code: String, name: String)] = [
    ("C", "A Coruña"), ("VI", "Álava"), ("AB", "Albacete"), ("A", "Alicante"), ("AL", "Almería"), ("O", "Asturias"), ("AV", "Ávila"),
    ("BA", "Badajoz"), ("PM", "Baleares"), ("B", "Barcelona"), ("BI", "Bizkaia"), ("BU", "Burgos"), ("CC", "Cáceres"), ("CA", "Cádiz"),
    ("S", "Cantabria"), ("CS", "Castellón"), ("CE", "Ceuta"), ("CR", "Ciudad Real"), ("CO", "Córdoba"), ("CU", "Cuenca"), ("SS", "Gipuzkoa"),
    ("GI", "Girona"), ("GR", "Granada"), ("GU", "Guadalajara"), ("H", "Huelva"), ("HU", "Huesca"), ("J", "Jaén"), ("LO", "La Rioja"),
    ("GC", "Las Palmas"), ("LE", "León"), ("L", "Lleida"), ("LU", "Lugo"), ("M", "Madrid"), ("MA", "Málaga"), ("ML", "Melilla"),
    ("MU", "Murcia"), ("NA", "Navarra"), ("OR", "Ourense"), ("P", "Palencia"), ("PO", "Pontevedra"), ("SA", "Salamanca"),
    ("TF", "Santa Cruz de Tenerife"), ("SG", "Segovia"), ("SE", "Sevilla"), ("SO", "Soria"), ("T", "Tarragona"), ("TE", "Teruel"),
    ("TO", "Toledo"), ("V", "Valencia"), ("VA", "Valladolid"), ("ZA", "Zamora"), ("Z", "Zaragoza"),
]
