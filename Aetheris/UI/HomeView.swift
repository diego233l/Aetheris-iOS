import SwiftUI

struct HomeView: View {
    @EnvironmentObject var store: Store
    @EnvironmentObject var router: Router

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 0) {
                header
                ForEach(Array(store.home.enumerated()), id: \.offset) { _, b in block(b) }
                footer
            }
            .padding(.bottom, 32)
        }
        .refreshable { await store.refresh(force: true) }
        .background(Color.cream.ignoresSafeArea())
        .toolbar(.hidden, for: .navigationBar)
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 10) {
                Image("LogoBrown").resizable().scaledToFit().frame(width: 40, height: 40)
                VStack(alignment: .leading, spacing: 0) {
                    Text("AETHERIS").font(F.bold(19)).tracking(3.4).foregroundStyle(Color.ink)
                    Text("Velas, melts y aromas").font(F.italic(13)).foregroundStyle(Color.ink.opacity(0.7))
                }
                Spacer()
            }
            .padding(.horizontal, 20).padding(.top, 8).padding(.bottom, 4)
            SearchField { router.push(.search) }.padding(.horizontal, 20).padding(.vertical, 10)
            Text(store.announcement ?? "🐾 Fragancias premium · Libre de químicos · 100 % natural")
                .font(F.bold(13)).foregroundStyle(Color.cream).multilineTextAlignment(.center)
                .frame(maxWidth: .infinity).padding(.vertical, 8)
                .liquidGlass(Capsule(), tint: Color.brownDeep, fallback: .brownDeep)
                .padding(.horizontal, 20).padding(.vertical, 4)
        }
    }

    @ViewBuilder
    private func block(_ b: HomeBlock) -> some View {
        switch b {
        case .hero(let slides): HeroView(slides: slides)
        case .newArrivals:
            let list = Array(store.products.filter(\.available).sorted { $0.publishedAt > $1.publishedAt }.prefix(10))
            if !list.isEmpty {
                SectionHeader(title: "Novedades", action: "Ver todo") { router.push(.collection("all", "Todos los productos")) }
                ProductRow(products: list)
            }
        case .onSale:
            let list = store.products.filter { $0.onSale && $0.available }
            if !list.isEmpty { SectionHeader(title: "Ofertas"); ProductRow(products: list) }
        case .featuredProduct(let h):
            if let p = store.product(h) { FeaturedProductView(product: p) }
        case .collectionRow(let title, let handles):
            SectionHeader(title: title)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 12) {
                    ForEach(handles, id: \.self) { h in
                        let c = store.collections[h]
                        CollectionCard(title: c?.title ?? h.replacingOccurrences(of: "-", with: " ").capitalized, image: c?.image) {
                            router.push(.collection(h, c?.title ?? ""))
                        }.frame(width: 150)
                    }
                }.padding(.horizontal, 20)
            }
        case .productRow(let title, let handles, let seeAll):
            let list = handles.compactMap { store.product($0) }
            if !list.isEmpty {
                if let seeAll { SectionHeader(title: title, action: "Ver todo") { router.push(.collection(seeAll, title)) } }
                else { SectionHeader(title: title) }
                ProductRow(products: list)
            }
        case .values(let items): ValuesView(items: items)
        case .story(let title, let text, let image): StoryView(title: title, text: text, image: image)
        case .reviews(let title, let rating, let count): ReviewsView(title: title, rating: rating, count: count)
        }
    }

    private var footer: some View {
        VStack(spacing: 4) {
            Image("LogoBrown").resizable().scaledToFit().frame(width: 54, height: 54)
            Text("Aetheris").font(F.title).foregroundStyle(Color.ink).padding(.top, 4)
            Text("Cera de soja 100 % natural").font(F.italic(13)).foregroundStyle(Color.ink.opacity(0.65))
        }
        .frame(maxWidth: .infinity).padding(.top, 40)
    }
}

struct ProductRow: View {
    let products: [Product]
    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            LazyHStack(alignment: .top, spacing: 14) {
                ForEach(products) { ProductCard(product: $0).frame(width: 160) }
            }.padding(.horizontal, 20)
        }
    }
}

struct HeroView: View {
    @EnvironmentObject var router: Router
    let slides: [Slide]
    @State private var page = 0
    @State private var paused = false

    var body: some View {
        VStack(spacing: 12) {
            TabView(selection: $page) {
                ForEach(Array(slides.enumerated()), id: \.offset) { i, s in
                    Button { router.link(s.link, title: s.title) } label: {
                        VStack(spacing: 0) {
                            RemoteImage(url: s.image, width: 1200)
                                .aspectRatio(2, contentMode: .fit)
                                .clipShape(RoundedRectangle(cornerRadius: bigRadius, style: .continuous))
                            if !s.title.isEmpty { Text(s.title).font(F.headline).foregroundStyle(Color.ink).lineLimit(2).padding(.top, 14) }
                            if !s.text.isEmpty { Text(s.text).font(F.regular(14.5)).foregroundStyle(Color.ink.opacity(0.8)).lineLimit(2).padding(.top, 4) }
                            Text(s.button.isEmpty ? "Descubrir" : s.button).font(F.label).foregroundStyle(Color.cream)
                                .padding(.horizontal, 22).padding(.vertical, 10).background(Capsule().fill(Color.brown)).padding(.top, 12)
                            Spacer(minLength: 0)
                        }
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 20)
                    }
                    .buttonStyle(PressStyle())
                    .tag(i)
                }
            }
            .tabViewStyle(.page(indexDisplayMode: .never))
            .frame(height: UIScreen.main.bounds.width / 2 + 150)
            if slides.count > 1 {
                HStack(spacing: 6) {
                    ForEach(0..<slides.count, id: \.self) { i in
                        Capsule().fill(i == page ? Color.brown : Color.tan.opacity(0.45)).frame(width: i == page ? 22 : 7, height: 7)
                    }
                }
                .padding(.horizontal, hasLiquidGlass ? 10 : 0).padding(.vertical, hasLiquidGlass ? 7 : 0)
                .liquidGlass(Capsule(), fallback: .clear)
                .animation(.spring(response: 0.3), value: page)
            }
        }
        .padding(.top, 14)
        .task {
            #if DEBUG
            if ProcessInfo.processInfo.environment["AE_SCREEN"] != nil { return } // capturas: carrusel quieto
            #endif
            while !Task.isCancelled && slides.count > 1 {
                try? await Task.sleep(nanoseconds: 5_500_000_000)
                withAnimation(.easeInOut(duration: 0.5)) { page = (page + 1) % slides.count }
            }
        }
    }
}

struct FeaturedProductView: View {
    @EnvironmentObject var router: Router
    let product: Product
    var body: some View {
        SectionHeader(title: "Destacado")
        Button { router.push(.product(product.handle)) } label: {
            VStack(alignment: .leading, spacing: 0) {
                RemoteImage(url: product.image, width: 1000)
                    .aspectRatio(1.25, contentMode: .fit)
                    .clipShape(RoundedRectangle(cornerRadius: bigRadius, style: .continuous))
                    .overlay(alignment: .topTrailing) { FavButton(handle: product.handle).padding(12) }
                Text(product.title).font(F.section).foregroundStyle(Color.ink).multilineTextAlignment(.leading).padding(.top, 14)
                PriceView(product: product).padding(.top, 6)
            }
        }
        .buttonStyle(PressStyle())
        .padding(.horizontal, 20)
        PillButton(text: product.available ? "Ver producto" : "Ver (agotado)") { router.push(.product(product.handle)) }
            .padding(.horizontal, 20).padding(.top, 14)
    }
}

struct ValuesView: View {
    let items: [String]
    private let icons = ["sparkles", "leaf.fill", "flame.fill"]
    var body: some View {
        VStack(spacing: 10) {
            ForEach(Array(items.enumerated()), id: \.offset) { i, t in
                HStack(spacing: 14) {
                    Image(systemName: icons[i % icons.count]).foregroundStyle(Color.cream).frame(width: 42, height: 42).background(Circle().fill(Color.brown))
                    Text(t).font(F.regular(14.5)).foregroundStyle(Color.ink).frame(maxWidth: .infinity, alignment: .leading)
                }
                .padding(16).background(RoundedRectangle(cornerRadius: cardRadius).fill(Color.creamDark.opacity(0.55)))
            }
        }
        .padding(.horizontal, 20).padding(.top, 28)
    }
}

struct StoryView: View {
    let title: String; let text: String; let image: String?
    @State private var open = false
    var body: some View {
        SectionHeader(title: title.isEmpty ? "Nuestra historia" : title)
        VStack(alignment: .leading, spacing: 0) {
            if let image {
                RemoteImage(url: image, width: 1000).aspectRatio(1.6, contentMode: .fit)
                    .clipShape(RoundedRectangle(cornerRadius: bigRadius, style: .continuous))
            }
            Text(text).font(F.regular(14.5)).foregroundStyle(Color.ink).lineLimit(open ? nil : 4).padding(.top, 14)
            Button(open ? "Leer menos" : "Leer más") { withAnimation { open.toggle() } }.font(F.bold(13)).foregroundStyle(Color.brown).padding(.top, 8)
        }
        .padding(.horizontal, 20)
    }
}

struct ReviewsView: View {
    let title: String; let rating: String; let count: String
    var body: some View {
        HStack {
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(F.title).foregroundStyle(Color.cream)
                HStack(spacing: 2) { ForEach(0..<5, id: \.self) { _ in Image(systemName: "star.fill").foregroundStyle(Color(hex: 0xF2C46D)) } }
            }
            Spacer()
            VStack(alignment: .trailing) {
                Text(rating.replacingOccurrences(of: ".", with: ",")).font(F.headline).foregroundStyle(Color.cream)
                Text("\(count) opiniones").font(F.small).foregroundStyle(Color.cream.opacity(0.85))
            }
        }
        .padding(18).background(RoundedRectangle(cornerRadius: cardRadius).fill(Color.brown))
        .padding(.horizontal, 20).padding(.top, 28)
    }
}
