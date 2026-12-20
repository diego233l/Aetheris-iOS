import SwiftUI
import UIKit
import ImageIO

// Paleta exacta del tema de byaetheris.es
extension Color {
    init(hex: UInt32) { self.init(red: Double((hex >> 16) & 0xFF) / 255, green: Double((hex >> 8) & 0xFF) / 255, blue: Double(hex & 0xFF) / 255) }
    static let cream = Color(hex: 0xEDE0D4)
    static let creamDark = Color(hex: 0xE3D2C2)
    static let sand = Color(hex: 0xE7D8CA)     // un punto más oscuro que el fondo (sustituye al blanco)
    static let ink = Color(hex: 0x80543D)      // texto principal de la web
    static let brown = Color(hex: 0x8D5433)    // botones
    static let brownDeep = Color(hex: 0x7F5539)
    static let tan = Color(hex: 0xB08968)
    static let espresso = Color(hex: 0x2F1C11)
    static let saleRed = Color(hex: 0xB4442E)
    static let sold = Color(hex: 0x9E8A7C)
    static let okGreen = Color(hex: 0x6B8F4E)
}

enum F {
    static func regular(_ s: CGFloat) -> Font { .custom("Baskervville-Regular", size: s) }
    static func bold(_ s: CGFloat) -> Font { .custom("Baskervville-Bold", size: s) }
    static func italic(_ s: CGFloat) -> Font { .custom("Baskervville-BoldItalic", size: s) }
    static let display = regular(34)
    static let headline = regular(24)
    static let section = regular(21)
    static let title = bold(17)
    static let body = regular(16)
    static let small = regular(13.5)
    static let label = bold(14)
    static let tiny = bold(11)
}

let cardRadius: CGFloat = 18   // --product-card-corner-radius
let bigRadius: CGFloat = 26

// MARK: - Imágenes remotas (caché + reducción al decodificar)

actor ImageLoader {
    static let shared = ImageLoader()
    private let cache = NSCache<NSURL, UIImage>()
    private var running: [URL: Task<UIImage?, Never>] = [:]
    private let session: URLSession = {
        let c = URLSessionConfiguration.default
        c.urlCache = URLCache(memoryCapacity: 30 << 20, diskCapacity: 150 << 20)
        c.requestCachePolicy = .returnCacheDataElseLoad
        return URLSession(configuration: c)
    }()

    init() { cache.totalCostLimit = 80 << 20 }

    func cached(_ url: URL) -> UIImage? { cache.object(forKey: url as NSURL) }

    func load(_ url: URL, maxPixel: CGFloat) async -> UIImage? {
        if let i = cache.object(forKey: url as NSURL) { return i }
        if let t = running[url] { return await t.value }
        let session = self.session
        let t = Task<UIImage?, Never> {
            guard let res = try? await session.data(from: url) else { return nil }
            let data = res.0
            guard data.count <= 12 << 20,
                  let src = CGImageSourceCreateWithData(data as CFData, nil),
                  let cg = CGImageSourceCreateThumbnailAtIndex(src, 0, [kCGImageSourceCreateThumbnailFromImageAlways: true,
                                                                       kCGImageSourceThumbnailMaxPixelSize: maxPixel,
                                                                       kCGImageSourceCreateThumbnailWithTransform: true] as CFDictionary)
            else { return nil }
            return UIImage(cgImage: cg)
        }
        running[url] = t
        let img = await t.value
        running[url] = nil
        if let img { cache.setObject(img, forKey: url as NSURL, cost: Int(img.size.width * img.size.height * 4)) }
        return img
    }
}

struct RemoteImage: View {
    let url: String?
    var width: Int = 600
    var mode: ContentMode = .fill
    @State private var image: UIImage?

    var body: some View {
        let u = img(url, width)
        ZStack {
            Color.creamDark.opacity(0.6)
            if let image {
                Image(uiImage: image).resizable().aspectRatio(contentMode: mode).transition(.opacity)
            }
        }
        .clipped()
        .task(id: u) {
            guard let u else { image = nil; return }
            if let c = await ImageLoader.shared.cached(u) { image = c; return }
            let i = await ImageLoader.shared.load(u, maxPixel: CGFloat(width) * 1.5)
            withAnimation(.easeOut(duration: 0.25)) { image = i }
        }
    }
}

// MARK: - Componentes

struct PressStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.scaleEffect(configuration.isPressed ? 0.97 : 1).animation(.spring(response: 0.25), value: configuration.isPressed)
    }
}

struct PillButton: View {
    let text: String
    var icon: String? = nil
    var outlined = false
    var enabled = true
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            HStack(spacing: 10) {
                if let icon { Image(systemName: icon) }
                Text(text).font(F.label)
            }
            .foregroundStyle(outlined ? Color.brown : Color.cream)
            .frame(maxWidth: .infinity, minHeight: 54)
            .padding(.horizontal, 20)
            .contentShape(Capsule())
            .liquidGlass(Capsule(), tint: outlined ? nil : (enabled ? Color.brown : Color.sold.opacity(0.5)), interactive: enabled,
                         fallback: outlined ? .clear : .brown)
            .overlay(Capsule().stroke(outlined ? Color.brown : .clear, lineWidth: 1.5))
        }
        .buttonStyle(PressStyle())
        .disabled(!enabled)
    }
}

struct Chip: View {
    let text: String
    var selected = false
    var enabled = true
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            Text(text).font(F.bold(14))
                .strikethrough(!enabled && !selected)
                .foregroundStyle(selected ? Color.cream : (enabled ? Color.ink : Color.ink.opacity(0.4)))
                .padding(.horizontal, 16).padding(.vertical, 9)
                .background(Capsule().fill(selected ? Color.brown : .clear))
                .overlay(Capsule().stroke(selected ? Color.brown : Color.tan.opacity(enabled ? 1 : 0.4), lineWidth: 1))
        }.buttonStyle(.plain)
    }
}

struct Badge: View {
    let text: String; let color: Color
    var body: some View {
        Text(text).font(F.tiny).foregroundStyle(Color.cream).padding(.horizontal, 10).padding(.vertical, 4).background(Capsule().fill(color))
    }
}

struct PriceView: View {
    let product: Product
    var big = false
    var price: Double? = nil
    var compare: Double? = nil
    var body: some View {
        let p = price ?? product.minPrice
        let c = price != nil ? (compare.flatMap { $0 > p ? $0 : nil }) : product.compareAt
        let from = price == nil && product.maxPrice > product.minPrice
        HStack(spacing: 8) {
            Text((from ? "Desde " : "") + euros(p)).font(F.bold(big ? 22 : 15)).foregroundStyle(c != nil ? Color.saleRed : Color.ink)
            if let c { Text(euros(c)).font(F.regular(big ? 18 : 13)).strikethrough().foregroundStyle(Color.ink.opacity(0.55)) }
        }
    }
}

struct FavButton: View {
    @EnvironmentObject var store: Store
    let handle: String
    var size: CGFloat = 34
    var plain = false
    var body: some View {
        let on = store.favorites.contains(handle)
        Button { withAnimation(.spring(response: 0.3, dampingFraction: 0.5)) { store.toggleFavorite(handle) } } label: {
            Image(systemName: on ? "heart.fill" : "heart")
                .font(.system(size: size * 0.48, weight: .semibold))
                .foregroundStyle(on ? Color.saleRed : Color.ink)
                .scaleEffect(on ? 1.1 : 1)
                .frame(width: size, height: size)
                .modifier(FavBackground(plain: plain))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(on ? "Quitar de favoritos" : "Añadir a favoritos")
    }
}

struct ProductCard: View {
    @EnvironmentObject var router: Router
    let product: Product
    var body: some View {
        Button { router.push(.product(product.handle)) } label: {
            VStack(alignment: .leading, spacing: 0) {
                Color.sand
                    .aspectRatio(1, contentMode: .fit)
                    .overlay(RemoteImage(url: product.image, width: 500))
                    .overlay(product.available ? nil : Color.cream.opacity(0.45))
                    .overlay(alignment: .topLeading) {
                        if !product.available { Badge(text: "Agotado", color: .sold).padding(10) }
                        else if product.onSale { Badge(text: "Oferta", color: .saleRed).padding(10) }
                    }
                .clipShape(RoundedRectangle(cornerRadius: cardRadius, style: .continuous))
                .overlay(alignment: .topTrailing) { FavButton(handle: product.handle).padding(8) }
                Text(product.title).font(F.regular(14.5)).foregroundStyle(Color.ink).lineLimit(2).multilineTextAlignment(.leading)
                    .padding(.top, 10).padding(.horizontal, 2)
                PriceView(product: product).padding(.top, 4).padding(.horizontal, 2)
            }
        }
        .buttonStyle(PressStyle())
    }
}

struct CollectionCard: View {
    let title: String
    let image: String?
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            // el marco fija el tamaño; la imagen solo lo rellena (no puede desbordarlo)
            Color.creamDark
                .aspectRatio(0.82, contentMode: .fit)
                .overlay(RemoteImage(url: image, width: 500))
                .overlay(LinearGradient(stops: [.init(color: .clear, location: 0.55), .init(color: Color(hex: 0x2F1C11).opacity(0.67), location: 1)], startPoint: .top, endPoint: .bottom))
                .overlay(alignment: .bottomLeading) {
                    Text(title).font(F.title).foregroundStyle(Color.cream).lineLimit(2).multilineTextAlignment(.leading).padding(12)
                }
                .clipShape(RoundedRectangle(cornerRadius: cardRadius, style: .continuous))
        }.buttonStyle(PressStyle())
    }
}

struct SectionHeader: View {
    let title: String
    var action: String? = nil
    var onAction: (() -> Void)? = nil
    var body: some View {
        HStack {
            Text(title).font(F.section).foregroundStyle(Color.ink)
            Spacer()
            if let action, let onAction {
                Button(action: onAction) { HStack(spacing: 4) { Text(action).font(F.bold(13)); Image(systemName: "arrow.right").font(.system(size: 12, weight: .semibold)) }.foregroundStyle(Color.brown) }
            }
        }
        .padding(.horizontal, 20).padding(.top, 28).padding(.bottom, 14)
    }
}

struct QtyStepper: View {
    let qty: Int
    var small = false
    let onChange: (Int) -> Void
    var body: some View {
        let h: CGFloat = small ? 36 : 50
        HStack(spacing: 0) {
            Button { onChange(qty - 1) } label: { Image(systemName: "minus").frame(width: h, height: h) }.disabled(qty <= 1 && !small)
            Text("\(qty)").font(F.title).frame(minWidth: small ? 22 : 30)
            Button { onChange(qty + 1) } label: { Image(systemName: "plus").frame(width: h, height: h) }.disabled(qty >= 99)
        }
        .font(.system(size: small ? 13 : 16, weight: .semibold))
        .foregroundStyle(Color.ink)
        .modifier(StepperBackground())
    }
}

struct EmptyStateView: View {
    let icon: String; let title: String; let text: String
    var action: String? = nil
    var onAction: (() -> Void)? = nil
    var body: some View {
        VStack(spacing: 0) {
            Image(systemName: icon).font(.system(size: 40)).foregroundStyle(Color.brown).frame(width: 96, height: 96).background(Circle().fill(Color.creamDark))
            Text(title).font(F.section).foregroundStyle(Color.ink).multilineTextAlignment(.center).padding(.top, 20)
            Text(text).font(F.regular(14.5)).foregroundStyle(Color.ink.opacity(0.75)).multilineTextAlignment(.center).padding(.top, 8)
            if let action, let onAction { PillButton(text: action, action: onAction).frame(maxWidth: 260).padding(.top, 22) }
        }
        .padding(36).frame(maxWidth: .infinity)
    }
}

struct SearchField: View {
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            HStack(spacing: 10) {
                Image(systemName: "magnifyingglass").foregroundStyle(Color.ink.opacity(0.6))
                Text("Buscar quemadores, melts, aromas…").font(F.regular(15)).foregroundStyle(Color.ink.opacity(0.55))
                Spacer()
            }
            .padding(.horizontal, 18).frame(height: 48).contentShape(Capsule())
            .liquidGlass(Capsule(), interactive: true)
        }.buttonStyle(.plain)
    }
}

/// Distribuye elementos en filas que saltan de línea (chips de variantes, sugerencias).
struct FlowLayout: Layout {
    var spacing: CGFloat = 8
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let maxW = proposal.width ?? .infinity
        var x: CGFloat = 0, y: CGFloat = 0, rowH: CGFloat = 0, width: CGFloat = 0
        for s in subviews {
            let sz = s.sizeThatFits(.unspecified)
            if x > 0 && x + sz.width > maxW { x = 0; y += rowH + spacing; rowH = 0 }
            x += sz.width + spacing; rowH = max(rowH, sz.height); width = max(width, x - spacing)
        }
        return CGSize(width: width, height: y + rowH)
    }
    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.minX, y = bounds.minY, rowH: CGFloat = 0
        for s in subviews {
            let sz = s.sizeThatFits(.unspecified)
            if x > bounds.minX && x + sz.width > bounds.maxX { x = bounds.minX; y += rowH + spacing; rowH = 0 }
            s.place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(sz))
            x += sz.width + spacing; rowH = max(rowH, sz.height)
        }
    }
}

/// Títulos que la web escribe todo en MAYÚSCULAS ("OTOÑO" → "Otoño"); el resto se respeta.
func nice(_ t: String) -> String {
    t.contains(where: \.isLetter) && t == t.uppercased() ? t.lowercased().prefix(1).uppercased() + t.lowercased().dropFirst() : t
}

// MARK: - Liquid Glass (iOS 26) con alternativa para versiones anteriores

extension View {
    /// Cristal líquido de iOS 26 en la forma indicada; en iOS 16–18 conserva el relleno clásico de la app.
    @ViewBuilder
    func liquidGlass<S: Shape>(_ shape: S, tint: Color? = nil, interactive: Bool = false, fallback: Color = .sand) -> some View {
        if #available(iOS 26.0, *) {
            self.glassEffect(interactive ? Glass.regular.tint(tint).interactive() : Glass.regular.tint(tint), in: shape)
        } else {
            self.background(shape.fill(tint ?? fallback))
        }
    }

    /// Agrupa varios elementos de cristal para que se fundan y se transformen entre sí (iOS 26).
    @ViewBuilder
    func glassGroup(spacing: CGFloat = 12) -> some View {
        if #available(iOS 26.0, *) { GlassEffectContainer(spacing: spacing) { self } } else { self }
    }
}

var hasLiquidGlass: Bool { if #available(iOS 26.0, *) { return true } else { return false } }

private struct FavBackground: ViewModifier {
    let plain: Bool
    func body(content: Content) -> some View {
        if plain { content } else { content.liquidGlass(Circle(), interactive: true, fallback: Color.cream.opacity(0.9)) }
    }
}

private struct StepperBackground: ViewModifier {
    func body(content: Content) -> some View {
        if hasLiquidGlass { content.liquidGlass(Capsule(), interactive: true) }
        else { content.overlay(Capsule().stroke(Color.tan, lineWidth: 1)) }
    }
}
