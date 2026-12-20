import Foundation

/// Lectura de los datos públicos de la tienda Shopify: JSON del catálogo y HTML de la portada/menú.
enum HTML {

    // MARK: expresiones regulares

    private static var cache: [String: NSRegularExpression] = [:]
    private static let lock = NSLock()

    static func re(_ pattern: String, dotAll: Bool = false) -> NSRegularExpression {
        let key = (dotAll ? "s:" : "n:") + pattern
        lock.lock(); defer { lock.unlock() }
        if let r = cache[key] { return r }
        let r = try! NSRegularExpression(pattern: pattern, options: dotAll ? [.dotMatchesLineSeparators] : [])
        cache[key] = r
        return r
    }

    /// Primer grupo capturado (o la coincidencia completa si no hay grupos).
    static func firstMatch(_ pattern: String, in s: String, dotAll: Bool = false, group: Int = 1) -> String? {
        let ns = s as NSString
        guard let m = re(pattern, dotAll: dotAll).firstMatch(in: s, range: NSRange(location: 0, length: ns.length)) else { return nil }
        let g = m.numberOfRanges > group ? group : 0
        let r = m.range(at: g)
        return r.location == NSNotFound ? nil : ns.substring(with: r)
    }

    static func allMatches(_ pattern: String, in s: String, dotAll: Bool = false, group: Int = 1) -> [String] {
        let ns = s as NSString
        return re(pattern, dotAll: dotAll).matches(in: s, range: NSRange(location: 0, length: ns.length)).compactMap { m in
            let g = m.numberOfRanges > group ? group : 0
            let r = m.range(at: g)
            return r.location == NSNotFound ? nil : ns.substring(with: r)
        }
    }

    static func replace(_ pattern: String, in s: String, with t: String, dotAll: Bool = false) -> String {
        let ns = s as NSString
        return re(pattern, dotAll: dotAll).stringByReplacingMatches(in: s, range: NSRange(location: 0, length: ns.length), withTemplate: t)
    }

    // MARK: texto

    private static let entities: [String: String] = [
        "amp": "&", "lt": "<", "gt": ">", "quot": "\"", "apos": "'", "#39": "'", "nbsp": " ",
        "aacute": "á", "eacute": "é", "iacute": "í", "oacute": "ó", "uacute": "ú", "ntilde": "ñ",
        "Aacute": "Á", "Eacute": "É", "Iacute": "Í", "Oacute": "Ó", "Uacute": "Ú", "Ntilde": "Ñ",
        "uuml": "ü", "iexcl": "¡", "iquest": "¿", "euro": "€", "hellip": "…", "ndash": "–", "mdash": "—",
        "laquo": "«", "raquo": "»", "rsquo": "’", "lsquo": "‘", "rdquo": "”", "ldquo": "“", "middot": "·", "deg": "°",
    ]

    static func decodeEntities(_ s: String) -> String {
        guard s.contains("&") else { return s }
        var out = ""
        var i = s.startIndex
        while i < s.endIndex {
            if s[i] == "&", let semi = s[i...].prefix(12).firstIndex(of: ";") {
                let name = String(s[s.index(after: i)..<semi])
                var rep: String?
                if name.hasPrefix("#x") || name.hasPrefix("#X"), let v = UInt32(name.dropFirst(2), radix: 16), let u = Unicode.Scalar(v) { rep = String(Character(u)) }
                else if name.hasPrefix("#"), let v = UInt32(name.dropFirst()), let u = Unicode.Scalar(v) { rep = String(Character(u)) }
                else { rep = entities[name] }
                if let rep { out += rep; i = s.index(after: semi); continue }
            }
            out.append(s[i]); i = s.index(after: i)
        }
        return out
    }

    static func stripTags(_ html: String) -> String {
        decodeEntities(replace("<[^>]+>", in: html, with: " "))
    }

    /// HTML → texto legible: respeta saltos de párrafo y de línea, sin scripts ni estilos.
    static func text(_ html: String) -> String {
        var s = replace("<(script|style)[^>]*>.*?</\\1>", in: html, with: "", dotAll: true)
        s = replace("<br\\s*/?>", in: s, with: "\n")
        s = replace("</(p|div|li|h[1-6])>", in: s, with: "\n")
        s = replace("<li[^>]*>", in: s, with: "• ")
        s = replace("<[^>]+>", in: s, with: "")
        s = decodeEntities(s).replacingOccurrences(of: "\u{00a0}", with: " ").replacingOccurrences(of: "\u{200b}", with: "")
        s = replace("[ \\t]+", in: s, with: " ")
        s = replace(" *\\n *", in: s, with: "\n")
        s = replace("\\n{3,}", in: s, with: "\n\n")
        return s.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    static func clean(_ s: String) -> String {
        text(s).replacingOccurrences(of: "\n", with: " ").replacingOccurrences(of: "  ", with: " ").trimmingCharacters(in: .whitespaces)
    }

    static func urlDecode(_ s: String) -> String { s.removingPercentEncoding ?? s }

    // MARK: catálogo (JSON)

    static func parseProducts(_ data: Data) throws -> [Product] {
        guard let root = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let arr = root["products"] as? [[String: Any]] else { throw URLError(.cannotParseResponse) }
        return arr.compactMap(parseProduct)
    }

    private static func str(_ v: Any?) -> String? {
        switch v { case let s as String: return s; case let n as NSNumber: return n.stringValue; default: return nil }
    }
    private static func int64(_ v: Any?) -> Int64? {
        switch v { case let n as NSNumber: return n.int64Value; case let s as String: return Int64(s); default: return nil }
    }

    private static func parseProduct(_ o: [String: Any]) -> Product? {
        guard let id = int64(o["id"]) else { return nil }
        let imgs = (o["images"] as? [[String: Any]]) ?? []
        let images = imgs.compactMap { str($0["src"]) }.filter { !$0.isEmpty }
        var imageById: [Int64: String] = [:]
        for i in imgs { if let iid = int64(i["id"]), let s = str(i["src"]) { imageById[iid] = s } }
        let options = ((o["options"] as? [[String: Any]]) ?? []).map {
            ProductOption(name: str($0["name"]) ?? "", values: ($0["values"] as? [Any])?.compactMap(str) ?? [])
        }.filter { !($0.name == "Title" && $0.values == ["Default Title"]) }
        let variants: [Variant] = ((o["variants"] as? [[String: Any]]) ?? []).compactMap { v in
            guard let vid = int64(v["id"]) else { return nil }
            let fi = (v["featured_image"] as? [String: Any]).flatMap { str($0["src"]) }
            return Variant(
                id: vid,
                title: str(v["title"]) ?? "",
                price: Double(str(v["price"]) ?? "0") ?? 0,
                compareAt: str(v["compare_at_price"]).flatMap(Double.init),
                available: (v["available"] as? Bool) ?? false,
                options: ["option1", "option2", "option3"].compactMap { str(v[$0]) }.filter { !$0.isEmpty },
                image: fi ?? int64(v["image_id"]).flatMap { imageById[$0] }
            )
        }
        let tags: [String]
        if let t = o["tags"] as? [Any] { tags = t.compactMap(str) }
        else if let t = o["tags"] as? String { tags = t.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty } }
        else { tags = [] }
        return Product(id: id, handle: str(o["handle"]) ?? "", title: (str(o["title"]) ?? "").trimmingCharacters(in: .whitespaces),
                       bodyHtml: str(o["body_html"]) ?? "", type: str(o["product_type"]) ?? "", tags: tags,
                       publishedAt: str(o["published_at"]) ?? "", images: images, options: options, variants: variants)
    }

    static func parseCollections(_ data: Data) throws -> [StoreCollection] {
        guard let root = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let arr = root["collections"] as? [[String: Any]] else { throw URLError(.cannotParseResponse) }
        return arr.map {
            StoreCollection(handle: str($0["handle"]) ?? "", title: str($0["title"]) ?? "",
                            image: ($0["image"] as? [String: Any]).flatMap { str($0["src"]) },
                            count: Int(int64($0["products_count"]) ?? -1),
                            description: text(str($0["description"]) ?? ""))
        }
    }

    static func productHandles(_ data: Data) -> [String] {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let arr = root["products"] as? [[String: Any]] else { return [] }
        return arr.compactMap { str($0["handle"]) }
    }

    /// Colecciones "índice" sin productos (p. ej. Melts): subcolecciones enlazadas en su página.
    static func subCollections(_ html: String, of handle: String) -> [String] {
        guard let main = firstMatch("<main.*?</main>", in: html, dotAll: true, group: 0) else { return [] }
        var seen = Set<String>()
        return allMatches("href=\"/collections/([^\"/?#]+)", in: main).map(urlDecode)
            .filter { $0 != handle && $0 != "all" && seen.insert($0).inserted }
    }

    // MARK: portada, menú y franja (HTML de la web)

    static func parseHome(_ html: String) -> [HomeBlock] {
        let ns = html as NSString
        let marks = re("id=\"shopify-section-(template--[^\"]+)\"").matches(in: html, range: NSRange(location: 0, length: ns.length))
        var blocks: [HomeBlock] = []
        for (i, m) in marks.enumerated() {
            let start = m.range.location
            let end = i + 1 < marks.count ? marks[i + 1].range.location : min(ns.length, start + 400_000)
            let sec = ns.substring(with: NSRange(location: start, length: end - start))
            let id = ns.substring(with: m.range(at: 1))
            let name = id.components(separatedBy: "__").last ?? id
            if let b = parseSection(name, sec) { blocks.append(b) }
        }
        return blocks
    }

    private static func distinct(_ a: [String]) -> [String] { var s = Set<String>(); return a.filter { s.insert($0).inserted } }

    private static func parseSection(_ name: String, _ s: String) -> HomeBlock? {
        let h2 = firstMatch("<h2[^>]*>(.*?)</h2>", in: s, dotAll: true).map(clean) ?? ""
        if name.hasPrefix("slideshow") {
            let parts = s.components(separatedBy: "class=\"slideshow__slide ").dropFirst()
            let slides: [Slide] = parts.compactMap { p in
                guard let image = firstMatch("<img[^>]*src=\"([^\"]+)\"", in: p) else { return nil }
                let title = firstMatch("<h2[^>]*>(.*?)</h2>", in: p, dotAll: true).map(clean) ?? ""
                let body = firstMatch("class=\"banner__text[^\"]*\"[^>]*>(.*?)</div>", in: p, dotAll: true).map(clean) ?? ""
                let link = firstMatch("<a[^>]*href=\"([^\"]+)\"[^>]*class=\"[^\"]*button[^\"]*\"[^>]*>(.*?)</a>", in: p, dotAll: true, group: 1)
                let btn = firstMatch("<a[^>]*href=\"([^\"]+)\"[^>]*class=\"[^\"]*button[^\"]*\"[^>]*>(.*?)</a>", in: p, dotAll: true, group: 2).map(clean) ?? ""
                return Slide(image: decodeEntities(image), title: title, text: body, button: btn, link: link.map(decodeEntities))
            }
            return slides.isEmpty ? nil : .hero(slides)
        }
        if name.hasPrefix("featured_product") {
            return firstMatch("href=\"/products/([^\"/?#]+)", in: s).map { .featuredProduct(urlDecode($0)) }
        }
        if name.hasPrefix("collection_list") {
            let hs = distinct(allMatches("href=\"/collections/([^\"/?#]+)", in: s).map(urlDecode).filter { $0 != "all" })
            return hs.isEmpty ? nil : .collectionRow(title: h2.isEmpty ? "Colecciones" : h2, handles: hs)
        }
        if name.hasPrefix("featured_collection") {
            let hs = distinct(allMatches("href=\"/products/([^\"/?#]+)", in: s).map(urlDecode))
            let all = firstMatch("href=\"/collections/([^\"/?#]+)", in: s).map(urlDecode)
            return hs.isEmpty ? nil : .productRow(title: h2.isEmpty ? "Destacados" : h2, handles: hs, seeAll: all)
        }
        if name.hasPrefix("multicolumn") {
            let items = allMatches("<li[^>]*multicolumn-list__item.*?</li>", in: s, dotAll: true, group: 0).map(clean)
                .map { $0.hasPrefix("• ") ? String($0.dropFirst(2)) : $0 }.filter { !$0.isEmpty }
            return items.isEmpty ? nil : .values(items)
        }
        if name.hasPrefix("image_with_text") {
            let image = firstMatch("<img[^>]*src=\"([^\"]+)\"", in: s).map(decodeEntities)
            var body = firstMatch("class=\"image-with-text__text[^\"]*\"[^>]*>(.*?)</div>", in: s, dotAll: true).map(text) ?? ""
            if body.isEmpty {
                body = text(s)
                if body.hasPrefix(h2) { body = String(body.dropFirst(h2.count)) }
            }
            body = body.trimmingCharacters(in: .whitespacesAndNewlines)
            return body.isEmpty ? nil : .story(title: h2, text: body, image: image)
        }
        let plain = clean(s)
        if let rating = firstMatch("(\\d[.,]\\d{1,2})\\s*★\\s*\\(\\s*(\\d+)\\s*\\)", in: plain, group: 1),
           let count = firstMatch("(\\d[.,]\\d{1,2})\\s*★\\s*\\(\\s*(\\d+)\\s*\\)", in: plain, group: 2) {
            return .reviews(title: h2.isEmpty ? "Opiniones" : h2, rating: rating, count: count)
        }
        return nil
    }

    static func parseAnnouncement(_ html: String) -> String? {
        // 1) app "Essential Announcer": texto en un JSON dentro de la página
        if let raw = firstMatch("essentialAnnouncementConfigs\\s*=\\s*\\[\\{.*?\"title\":\"((?:[^\"\\\\]|\\\\.)*)\"", in: html, dotAll: true),
           let d = "{\"t\":\"\(raw)\"}".data(using: .utf8),
           let o = try? JSONSerialization.jsonObject(with: d) as? [String: String], let t = o["t"] {
            let v = replace("\\s+", in: t.replacingOccurrences(of: "\u{200b}", with: ""), with: " ").trimmingCharacters(in: .whitespaces)
            if !v.isEmpty { return v }
        }
        // 2) barra de anuncios del tema
        return firstMatch("class=\"announcement-bar__message[^\"]*\"[^>]*>(.*?)</(p|h2|span|div)>", in: html, dotAll: true).map(clean).flatMap { $0.isEmpty ? nil : $0 }
    }

    static func parseMenu(_ html: String) -> [MenuItem] {
        guard let nav = firstMatch("id=\"menu-drawer\".*?</nav>", in: html, dotAll: true, group: 0) else { return [] }
        final class Node { let title: String; let url: String?; var kids: [Node] = []; init(_ t: String, _ u: String?) { title = t; url = u } }
        let root = Node("", nil)
        var stack: [Node] = [root]
        var last: Node?
        for t in allMatches("<summary[^>]*>.*?</summary>|<a[^>]*href=\"[^\"]+\"[^>]*>.*?</a>|<ul[^>]*>|</ul>", in: nav, dotAll: true, group: 0) {
            if t.hasPrefix("<ul") { if let l = last { stack.append(l) } }
            else if t == "</ul>" { if stack.count > 1 { stack.removeLast() } }
            else {
                let n = Node(clean(t), t.hasPrefix("<summary") ? nil : firstMatch("href=\"([^\"]+)\"", in: t).map(decodeEntities))
                stack.last!.kids.append(n)
                last = n
            }
        }
        func conv(_ n: Node) -> MenuItem { MenuItem(title: n.title, url: n.url, children: n.kids.map(conv)) }
        return root.kids.map(conv).filter { $0.url != "/" && !$0.title.isEmpty }
    }
}
