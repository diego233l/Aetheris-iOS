import Foundation

let BASE = "https://byaetheris.es"

struct Variant: Hashable, Codable {
    let id: Int64
    let title: String
    let price: Double
    let compareAt: Double?
    let available: Bool
    let options: [String]
    let image: String?
}

struct ProductOption: Hashable, Codable {
    let name: String
    let values: [String]
}

struct Product: Hashable, Identifiable, Codable {
    let id: Int64
    let handle: String
    let title: String
    let bodyHtml: String
    let type: String
    let tags: [String]
    let publishedAt: String
    let images: [String]
    let options: [ProductOption]
    let variants: [Variant]

    var available: Bool { variants.contains { $0.available } }
    var minPrice: Double { variants.map(\.price).min() ?? 0 }
    var maxPrice: Double { variants.map(\.price).max() ?? 0 }
    var compareAt: Double? { variants.first { ($0.compareAt ?? 0) > $0.price }?.compareAt }
    var onSale: Bool { compareAt != nil }
    var image: String? { images.first }
    var url: String { "\(BASE)/products/\(handle)" }
    var hasRealVariants: Bool { variants.count > 1 || (options.count == 1 && options[0].values.count > 1) }

    /// Texto normalizado (sin tildes ni mayúsculas) para la búsqueda.
    var searchText: String {
        norm(title + " " + tags.joined(separator: " ") + " " + type + " " +
             variants.map(\.title).joined(separator: " ") + " " + HTML.stripTags(bodyHtml))
    }
}

struct StoreCollection: Hashable, Codable {
    let handle: String
    let title: String
    let image: String?
    let count: Int
    let description: String
}

struct MenuItem: Hashable, Codable {
    let title: String
    let url: String?
    let children: [MenuItem]

    var collectionHandle: String? {
        guard let url else { return nil }
        return HTML.firstMatch("/collections/([^/?#]+)", in: url)
    }
}

struct Slide: Hashable, Codable {
    let image: String
    let title: String
    let text: String
    let button: String
    let link: String?
}

/// Bloques de la portada, leídos de la web en su mismo orden.
enum HomeBlock: Hashable {
    case hero([Slide])
    case featuredProduct(String)
    case collectionRow(title: String, handles: [String])
    case productRow(title: String, handles: [String], seeAll: String?)
    case values([String])
    case story(title: String, text: String, image: String?)
    case reviews(title: String, rating: String, count: String)
    /// Bloques propios de la app (no existen en la web).
    case newArrivals
    case onSale
}

struct CartLine: Hashable, Codable, Identifiable {
    let variantId: Int64
    let productHandle: String
    let title: String
    let variantTitle: String
    let price: Double
    let image: String?
    var qty: Int
    var id: Int64 { variantId }
}

// MARK: - utilidades

func norm(_ s: String) -> String {
    s.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "es_ES")).lowercased()
}

/// URL de imagen de Shopify al ancho pedido (ahorra datos). Solo https: nunca file://, content://, http://.
func img(_ url: String?, _ width: Int) -> URL? {
    guard var u = url?.replacingOccurrences(of: "&amp;", with: "&").trimmingCharacters(in: .whitespaces), !u.isEmpty else { return nil }
    if u.hasPrefix("//") { u = "https:" + u }
    guard u.lowercased().hasPrefix("https://") else { return nil }
    u = u.replacingOccurrences(of: "([?&])width=\\d+&?", with: "$1", options: .regularExpression)
    while u.hasSuffix("&") || u.hasSuffix("?") { u.removeLast() }
    return URL(string: u + (u.contains("?") ? "&" : "?") + "width=\(width)")
}

func euros(_ v: Double) -> String {
    let f = NumberFormatter()
    f.locale = Locale(identifier: "es_ES")
    f.numberStyle = .decimal
    f.minimumFractionDigits = 2
    f.maximumFractionDigits = 2
    return (f.string(from: NSNumber(value: v)) ?? String(format: "%.2f", v)) + " €"
}
