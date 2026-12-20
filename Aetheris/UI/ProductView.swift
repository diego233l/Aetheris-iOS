import SwiftUI

struct ProductView: View {
    @EnvironmentObject var store: Store
    @EnvironmentObject var router: Router
    let handle: String

    var body: some View {
        if let p = store.product(handle) { ProductDetail(product: p) }
        else {
            EmptyStateView(icon: "magnifyingglass", title: "Producto no disponible", text: "Puede que ya no esté a la venta.", action: "Volver") { router.back() }
                .frame(maxHeight: .infinity).background(Color.cream.ignoresSafeArea())
        }
    }
}

private struct ProductDetail: View {
    @EnvironmentObject var store: Store
    @EnvironmentObject var router: Router
    let product: Product
    @State private var selected: [String] = []
    @State private var qty = 1
    @State private var page = 0
    @State private var descOpen = false

    private var images: [String] { product.images.isEmpty ? [product.image].compactMap { $0 } : product.images }
    private var firstAvail: Variant { product.variants.first(where: \.available) ?? product.variants[0] }
    private var variant: Variant { product.variants.first { $0.options == selected } ?? firstAvail }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                gallery
                VStack(alignment: .leading, spacing: 0) {
                    if !product.available { Text("AGOTADO").font(F.tiny).foregroundStyle(Color.sold) }
                    else if let c = variant.compareAt, c > variant.price {
                        Text("OFERTA · -\(Int(100 - variant.price / c * 100)) %").font(F.tiny).foregroundStyle(Color.saleRed)
                    }
                    Text(product.title).font(F.headline).foregroundStyle(Color.ink).padding(.top, 2)
                    PriceView(product: product, big: true, price: variant.price, compare: variant.compareAt).padding(.top, 8)
                    HStack(spacing: 6) {
                        Image(systemName: variant.available ? "checkmark.circle.fill" : "bell")
                            .foregroundStyle(variant.available ? Color.okGreen : Color.sold)
                        Text(variant.available ? "Disponible" : "Sin stock ahora mismo").font(F.small).foregroundStyle(Color.ink)
                    }.padding(.top, 6)
                    options
                    description.padding(.top, 22)
                    Button { if let u = URL(string: "\(BASE)/policies/shipping-policy") { router.push(.web(u, "Envíos")) } } label: {
                        HStack(spacing: 12) {
                            Image(systemName: "shippingbox").foregroundStyle(Color.brown)
                            Text("Envíos y devoluciones").font(F.regular(14.5)); Spacer()
                            Image(systemName: "chevron.right").opacity(0.5)
                        }
                        .foregroundStyle(Color.ink).padding(.vertical, 16).contentShape(Rectangle())
                        .overlay(alignment: .top) { Rectangle().fill(Color.tan.opacity(0.3)).frame(height: 1) }
                        .overlay(alignment: .bottom) { Rectangle().fill(Color.tan.opacity(0.3)).frame(height: 1) }
                    }.buttonStyle(.plain).padding(.top, 10)
                }
                .padding(.horizontal, 20).padding(.vertical, 18)
                if !related.isEmpty { SectionHeader(title: "También te puede gustar"); ProductRow(products: related) }
                Spacer(minLength: 40)
            }
        }
        .background(Color.cream.ignoresSafeArea())
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItemGroup(placement: .navigationBarTrailing) {
                if let u = URL(string: product.url) { ShareLink(item: u, subject: Text(product.title)) { Image(systemName: "square.and.arrow.up") } }
                FavButton(handle: product.handle, size: 34, plain: hasLiquidGlass)
            }
        }
        .safeAreaInset(edge: .bottom) { bottomBar }
        .onAppear { if selected.isEmpty { selected = firstAvail.options } }
        .onChange(of: variant.id) { _ in
            if let vi = variant.image?.components(separatedBy: "?").first,
               let i = images.firstIndex(where: { $0.components(separatedBy: "?").first == vi }) { withAnimation { page = i } }
        }
    }

    private var gallery: some View {
        ZStack(alignment: .bottom) {
            TabView(selection: $page) {
                ForEach(Array(images.enumerated()), id: \.offset) { i, u in RemoteImage(url: u, width: 1200).tag(i) }
            }
            .tabViewStyle(.page(indexDisplayMode: .never))
            if images.count > 1 {
                HStack(spacing: 4) {
                    ForEach(0..<min(images.count, 12), id: \.self) { i in
                        Capsule().fill(i == page ? Color.brown : Color.tan.opacity(0.5)).frame(width: i == page ? 16 : 6, height: 6)
                    }
                }
                .padding(.horizontal, 8).padding(.vertical, 6).liquidGlass(Capsule(), fallback: Color.cream.opacity(0.8)).padding(.bottom, 14)
                .animation(.spring(response: 0.3), value: page)
            }
        }
        .aspectRatio(1, contentMode: .fit)
        .background(Color.sand)
    }

    @ViewBuilder private var options: some View {
        ForEach(Array(product.options.enumerated()), id: \.offset) { oi, opt in
            if opt.values.count > 1 {
                Text("\(opt.name): \(oi < selected.count ? selected[oi] : "")").font(F.bold(14)).foregroundStyle(Color.ink).padding(.top, 20)
                FlowLayout {
                    ForEach(opt.values, id: \.self) { v in
                        let combo: [String] = { var c = selected; if oi < c.count { c[oi] = v }; return c }()
                        let avail = product.variants.contains { $0.options == combo && $0.available }
                        Chip(text: v, selected: oi < selected.count && selected[oi] == v, enabled: avail) { if oi < selected.count { selected[oi] = v } }
                    }
                }.padding(.top, 10)
            }
        }
    }

    /// Descripción como texto (sin enlaces: nada que abrir desde el HTML de la tienda).
    @ViewBuilder private var description: some View {
        let text = HTML.text(product.bodyHtml)
        if !text.isEmpty {
            Text("Descripción").font(F.title).foregroundStyle(Color.ink)
            Text(text).font(F.regular(14.5)).foregroundStyle(Color.ink).lineLimit(descOpen ? nil : 6).padding(.top, 8)
            if text.count > 280 {
                Button { withAnimation { descOpen.toggle() } } label: {
                    HStack(spacing: 4) { Text(descOpen ? "Ver menos" : "Ver más"); Image(systemName: descOpen ? "chevron.up" : "chevron.down") }
                        .font(F.bold(13)).foregroundStyle(Color.brown).padding(.vertical, 8)
                }
            }
        }
    }

    /// Relacionados: palabras del nombre en común (aroma, tipo, temporada); se completa hasta 8.
    private var related: [Product] {
        let stop: Set<String> = ["de", "del", "la", "el", "los", "las", "con", "para", "formato", "pack"]
        func words(_ t: String) -> Set<String> {
            Set(norm(t).components(separatedBy: CharacterSet.alphanumerics.inverted).filter { $0.count > 2 && !stop.contains($0) })
        }
        let mine = words(product.title)
        let pool = store.products.filter { $0.id != product.id && $0.available }
        let scored = pool.map { ($0, words($0.title).intersection(mine).count) }.filter { $0.1 > 0 }.sorted { $0.1 > $1.1 }.map(\.0)
        var rng = SeededRandom(seed: UInt64(bitPattern: product.id))
        var out: [Product] = []; var seen = Set<Int64>()
        for p in scored + pool.shuffled(using: &rng) where seen.insert(p.id).inserted { out.append(p); if out.count == 8 { break } }
        return out
    }

    private var bottomBar: some View {
        VStack {
            if variant.available {
                HStack(spacing: 12) {
                    QtyStepper(qty: qty) { qty = max(1, min(99, $0)) }
                    PillButton(text: "Añadir · " + euros(variant.price * Double(qty)), icon: "bag.fill") {
                        store.addToCart(product, variant, qty: qty)
                        qty = 1
                        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
                        router.show("Añadido al carrito")
                    }
                }
            } else {
                let on = store.alerts.contains(product.handle)
                PillButton(text: on ? "Te avisaremos cuando vuelva" : "Avísame cuando vuelva", icon: on ? "bell.fill" : "bell", outlined: on) {
                    store.toggleAlert(product.handle)
                    if !on { Notifier.requestPermission() }
                    router.show(on ? "Aviso cancelado" : "Te avisaremos en cuanto haya stock")
                }
            }
        }
        .glassGroup(spacing: 12)
        .padding(.horizontal, 20).padding(.vertical, 12)
        // iOS 26: los controles flotan en cristal sobre el contenido; antes, barra crema clásica
        .background {
            if hasLiquidGlass {
                LinearGradient(colors: [Color.cream.opacity(0), Color.cream.opacity(0.92)], startPoint: .top, endPoint: .center).ignoresSafeArea()
            } else {
                Color.cream.shadow(color: .black.opacity(0.12), radius: 12).ignoresSafeArea()
            }
        }
    }
}

/// Aleatorio reproducible (mismos recomendados cada vez que se abre el mismo producto).
struct SeededRandom: RandomNumberGenerator {
    var state: UInt64
    init(seed: UInt64) { state = seed &+ 0x9E3779B97F4A7C15 }
    mutating func next() -> UInt64 {
        state &+= 0x9E3779B97F4A7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58476D1CE4E5B9
        z = (z ^ (z >> 27)) &* 0x94D049BB133111EB
        return z ^ (z >> 31)
    }
}
