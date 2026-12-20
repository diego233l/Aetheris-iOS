import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// Acceso a los datos públicos de la tienda (sin claves).
enum Api {
    /// Máximo aceptado por respuesta: evita respuestas gigantes.
    static let maxBytes = 12 * 1024 * 1024

    struct Response { let code: Int; let data: Data?; let etag: String? }

    static let session: URLSession = {
        let c = URLSessionConfiguration.default
        c.timeoutIntervalForRequest = 20
        c.requestCachePolicy = .reloadIgnoringLocalCacheData
        c.httpAdditionalHeaders = ["User-Agent": "AetherisPlus-iOS/1.0"]
        return URLSession(configuration: c)
    }()

    static func get(_ path: String, etag: String? = nil) async throws -> Response {
        guard let url = URL(string: path.hasPrefix("/") ? BASE + path : path), Links.isStore(url) else { throw URLError(.badURL) }
        var r = URLRequest(url: url)
        if let etag, !etag.isEmpty { r.setValue(etag, forHTTPHeaderField: "If-None-Match") }
        let (data, resp) = try await session.data(for: r)
        let http = resp as? HTTPURLResponse
        let code = http?.statusCode ?? 0
        if code == 304 { return Response(code: 304, data: nil, etag: etag) }
        guard code == 200 else { throw URLError(.badServerResponse) }
        guard data.count <= maxBytes else { throw URLError(.dataLengthExceedsMaximum) }
        return Response(code: 200, data: data, etag: http?.value(forHTTPHeaderField: "ETag"))
    }

    static func collectionHandles(_ handle: String) async throws -> [String] {
        let h = handle.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? handle
        let r = try await get("/collections/\(h)/products.json?limit=250")
        return r.data.map(HTML.productHandles) ?? []
    }

    static func subCollections(_ handle: String) async throws -> [String] {
        let h = handle.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? handle
        let r = try await get("/collections/\(h)")
        guard let d = r.data, let html = String(data: d, encoding: .utf8) else { return [] }
        return HTML.subCollections(html, of: handle)
    }
}
