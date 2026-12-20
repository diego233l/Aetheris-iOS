import Foundation
import SwiftUI
import Network

/// Fuente única de datos: muestra al instante lo guardado en disco y lo refresca desde la tienda.
@MainActor
final class Store: ObservableObject {
    static let shared = Store()

    @Published private(set) var products: [Product] = []
    @Published private(set) var collections: [String: StoreCollection] = [:]
    @Published private(set) var home: [HomeBlock] = []
    @Published private(set) var menu: [MenuItem] = []
    @Published private(set) var announcement: String?
    @Published private(set) var loading = false
    @Published private(set) var error = false
    @Published private(set) var online = true

    @Published private(set) var cart: [CartLine] = []
    @Published private(set) var favorites: Set<String> = []
    @Published private(set) var alerts: Set<String> = []
    @Published var recent: [String] = []

    private var byHandle: [String: Product] = [:]
    private var collectionCache: [String: [String]] = [:]
    private var subCache: [String: [String]] = [:]
    private let defaults = UserDefaults.standard
    private let monitor = NWPathMonitor()
    private var refreshing = false

    private let dir: URL = {
        let d = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("tienda", isDirectory: true)
        try? FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
        // excluido de la copia de iCloud: son datos públicos que se vuelven a descargar
        var u = d; var v = URLResourceValues(); v.isExcludedFromBackup = true; try? u.setResourceValues(v)
        return d
    }()

    private init() {
        favorites = Set(defaults.stringArray(forKey: "favorites") ?? [])
        alerts = Set(defaults.stringArray(forKey: "alerts") ?? [])
        recent = defaults.stringArray(forKey: "recent") ?? []
        if let d = defaults.data(forKey: "cart"), let c = try? JSONDecoder().decode([CartLine].self, from: d) { cart = c }
        loadCache()
        startMonitor()
    }

    // MARK: red

    private func startMonitor() {
        monitor.pathUpdateHandler = { [weak self] path in
            let ok = path.status == .satisfied
            Task { @MainActor in
                guard let self else { return }
                let was = self.online
                self.online = ok
                if ok && !was { await self.refresh(force: true) } // al volver la red, se actualiza todo
            }
        }
        monitor.start(queue: DispatchQueue(label: "red"))
    }

    // MARK: caché y actualización

    private func file(_ n: String) -> URL { dir.appendingPathComponent(n) }

    private func loadCache() {
        let dir = self.dir
        Task.detached(priority: .userInitiated) {
            let p = (try? Data(contentsOf: dir.appendingPathComponent("products.json"))).flatMap { try? HTML.parseProducts($0) }
            let c = (try? Data(contentsOf: dir.appendingPathComponent("collections.json"))).flatMap { try? HTML.parseCollections($0) }
            let h = try? String(contentsOf: dir.appendingPathComponent("home.html"), encoding: .utf8)
            let blocks = h.map(HTML.parseHome), menu = h.map(HTML.parseMenu), ann = h.flatMap(HTML.parseAnnouncement)
            await MainActor.run {
                if let p, self.products.isEmpty { self.setProducts(p) }
                if let c, self.collections.isEmpty { self.collections = Dictionary(c.map { ($0.handle, $0) }, uniquingKeysWith: { a, _ in a }) }
                if let blocks, self.home.isEmpty { self.home = Store.withAppBlocks(blocks) }
                if let menu, self.menu.isEmpty { self.menu = menu.isEmpty ? Store.fallbackMenu : menu }
                if let ann, self.announcement == nil { self.announcement = ann }
                if self.menu.isEmpty { self.menu = Store.fallbackMenu }
            }
        }
    }

    private func setProducts(_ p: [Product]) {
        products = p
        byHandle = Dictionary(p.map { ($0.handle, $0) }, uniquingKeysWith: { a, _ in a })
    }

    func product(_ handle: String) -> Product? { byHandle[handle] }

    func refresh(force: Bool = false) async {
        guard !refreshing else { return }
        refreshing = true; loading = true
        defer { refreshing = false; loading = false }
        var ok = false
        do {
            let r = try await Api.get("/products.json?limit=250", etag: (force || products.isEmpty) ? nil : defaults.string(forKey: "etag"))
            if r.code == 200, let d = r.data {
                let parsed = try await Task.detached { try HTML.parseProducts(d) }.value
                setProducts(parsed)
                try? d.write(to: file("products.json"), options: .atomic)
                defaults.set(r.etag, forKey: "etag")
            }
            ok = true
        } catch {}
        if let r = try? await Api.get("/collections.json?limit=250"), let d = r.data, let c = try? HTML.parseCollections(d) {
            collections = Dictionary(c.map { ($0.handle, $0) }, uniquingKeysWith: { a, _ in a })
            try? d.write(to: file("collections.json"), options: .atomic)
        }
        if let r = try? await Api.get("/"), let d = r.data, let html = String(data: d, encoding: .utf8) {
            let (blocks, menu, ann) = await Task.detached { (HTML.parseHome(html), HTML.parseMenu(html), HTML.parseAnnouncement(html)) }.value
            if !blocks.isEmpty { home = Store.withAppBlocks(blocks) }
            if !menu.isEmpty { self.menu = menu }
            if let ann { announcement = ann }
            try? d.write(to: file("home.html"), options: .atomic)
        }
        if home.isEmpty { home = Store.withAppBlocks([]) }
        collectionCache.removeAll()
        error = !ok && products.isEmpty
    }

    /// Bloques propios de la app: Novedades tras el carrusel y Ofertas si las hay.
    static func withAppBlocks(_ blocks: [HomeBlock]) -> [HomeBlock] {
        var out = blocks
        let heroIdx = out.firstIndex { if case .hero = $0 { return true }; return false }
        let at = heroIdx.map { $0 + 1 } ?? 0
        out.insert(.newArrivals, at: at)
        out.insert(.onSale, at: min(out.count, at + 2))
        if !blocks.contains(where: { if case .collectionRow = $0 { return true }; return false }) {
            out.append(.collectionRow(title: "Nuestras colecciones", handles: ["quemadores", "wax-melts", "experiencias-aromaticas", "velas-de-te", "ambientadores-de-coche"]))
        }
        return out
    }

    func collectionProducts(_ handle: String) async -> [Product] {
        if handle == "all" { return products }
        if let hs = collectionCache[handle] { return hs.compactMap { byHandle[$0] } }
        guard let hs = try? await Api.collectionHandles(handle) else { return [] }
        collectionCache[handle] = hs
        return hs.compactMap { byHandle[$0] }
    }

    func subCollections(_ handle: String) async -> [String] {
        if let s = subCache[handle] { return s }
        let s = (try? await Api.subCollections(handle)) ?? []
        subCache[handle] = s
        return s
    }

    // MARK: favoritos y avisos

    func toggleFavorite(_ h: String) {
        if favorites.contains(h) { favorites.remove(h) } else { favorites.insert(h) }
        defaults.set(Array(favorites), forKey: "favorites")
    }

    func toggleAlert(_ h: String) {
        if alerts.contains(h) { alerts.remove(h) } else { alerts.insert(h) }
        defaults.set(Array(alerts), forKey: "alerts")
    }

    func removeAlerts(_ hs: Set<String>) {
        guard !hs.isEmpty else { return }
        alerts.subtract(hs)
        defaults.set(Array(alerts), forKey: "alerts")
    }

    func saveSearch(_ t: String) {
        let s = t.trimmingCharacters(in: .whitespaces)
        guard s.count >= 2 else { return }
        recent = Array(([s] + recent.filter { $0.caseInsensitiveCompare(s) != .orderedSame }).prefix(8))
        defaults.set(recent, forKey: "recent")
    }

    // MARK: carrito

    func addToCart(_ p: Product, _ v: Variant, qty: Int) {
        if let i = cart.firstIndex(where: { $0.variantId == v.id }) {
            cart[i].qty = min(99, cart[i].qty + qty)
        } else {
            cart.append(CartLine(variantId: v.id, productHandle: p.handle, title: p.title,
                                 variantTitle: p.hasRealVariants ? v.title : "", price: v.price, image: v.image ?? p.image, qty: qty))
        }
        saveCart()
    }

    func setQty(_ variantId: Int64, _ qty: Int) {
        if qty <= 0 { cart.removeAll { $0.variantId == variantId } }
        else if let i = cart.firstIndex(where: { $0.variantId == variantId }) { cart[i].qty = min(99, qty) }
        saveCart()
    }

    func clearCart() { cart = []; saveCart() }

    private func saveCart() { defaults.set(try? JSONEncoder().encode(cart), forKey: "cart") }

    // MARK: ajustes de avisos

    var notifyNew: Bool {
        get { defaults.object(forKey: "notif_new") as? Bool ?? true }
        set { defaults.set(newValue, forKey: "notif_new"); objectWillChange.send() }
    }
    var notifyRestock: Bool {
        get { defaults.object(forKey: "notif_restock") as? Bool ?? true }
        set { defaults.set(newValue, forKey: "notif_restock"); objectWillChange.send() }
    }

    static let fallbackMenu: [MenuItem] = [
        MenuItem(title: "Quemadores", url: "/collections/quemadores", children: []),
        MenuItem(title: "Experiencias aromáticas", url: "/collections/experiencias-aromaticas", children: []),
        MenuItem(title: "Wax melts", url: "/collections/wax-melts", children: []),
        MenuItem(title: "Velas de té", url: "/collections/velas-de-te", children: []),
        MenuItem(title: "Packs", url: nil, children: [
            MenuItem(title: "Pack degustación", url: "/collections/pack-degustacion", children: []),
            MenuItem(title: "Packs de iniciación", url: "/collections/pack-iniciacion", children: []),
            MenuItem(title: "Packs aromaterapia", url: "/collections/aromaterapia", children: [])]),
        MenuItem(title: "Ambientación", url: nil, children: [
            MenuItem(title: "Ambientadores de coche", url: "/collections/ambientadores-de-coche", children: []),
            MenuItem(title: "Ambientación de hogar", url: "/collections/ambientacion-de-hogar", children: [])]),
    ]
}
