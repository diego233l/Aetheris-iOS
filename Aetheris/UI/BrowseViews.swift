import SwiftUI

private let grid = [GridItem(.flexible(), spacing: 14), GridItem(.flexible(), spacing: 14)]

/// Imagen de respaldo para colecciones sin foto: primer producto cuyo nombre encaje.
private func guessImage(_ handle: String, _ products: [Product]) -> String? {
    var w = norm(handle.split(separator: "-").first.map(String.init) ?? handle)
    if w.hasSuffix("s") { w.removeLast() }
    return products.first { norm($0.title).contains(w) && $0.image != nil }?.image
}

// MARK: - Explorar

struct ExploreView: View {
    @EnvironmentObject var store: Store
    @EnvironmentObject var router: Router

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                Text("Explorar").font(F.display).foregroundStyle(Color.ink).padding(.top, 12)
                SearchField { router.push(.search) }.padding(.vertical, 4)
                Button { router.push(.collection("all", "Todos los productos")) } label: {
                    HStack(spacing: 14) {
                        Image(systemName: "shippingbox.fill")
                        VStack(alignment: .leading) {
                            Text("Toda la tienda").font(F.title)
                            Text("\(store.products.count) productos").font(F.small).opacity(0.8)
                        }
                        Spacer()
                        Image(systemName: "chevron.right")
                    }
                    .foregroundStyle(Color.cream).padding(18)
                    .background(RoundedRectangle(cornerRadius: cardRadius).fill(Color.brown))
                }.buttonStyle(PressStyle())

                let tops = store.menu.filter { $0.children.isEmpty && $0.collectionHandle != nil }
                LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)], spacing: 12) {
                    ForEach(tops, id: \.self) { m in
                        let h = m.collectionHandle!
                        CollectionCard(title: m.title, image: store.collections[h]?.image ?? guessImage(h, store.products)) {
                            router.push(.collection(h, m.title))
                        }
                    }
                }
                ForEach(store.menu.filter { !$0.children.isEmpty }, id: \.self) { g in MenuGroupView(group: g) }
            }
            .padding(.horizontal, 20).padding(.bottom, 32)
        }
        .background(Color.cream.ignoresSafeArea())
        .toolbar(.hidden, for: .navigationBar)
    }
}

private struct MenuGroupView: View {
    @EnvironmentObject var router: Router
    let group: MenuItem
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(nice(group.title)).font(F.section).foregroundStyle(Color.ink).padding(.top, 14)
            VStack(spacing: 0) {
                ForEach(Array(group.children.enumerated()), id: \.offset) { i, c in
                    if c.children.isEmpty {
                        Button { router.link(c.url, title: c.title) } label: {
                            HStack { Text(nice(c.title)).font(F.body); Spacer(); Image(systemName: "chevron.right").opacity(0.5) }
                                .foregroundStyle(Color.ink).padding(.horizontal, 18).padding(.vertical, 16).contentShape(Rectangle())
                        }.buttonStyle(.plain)
                    } else {
                        VStack(alignment: .leading, spacing: 8) {
                            Text(nice(c.title)).font(F.bold(14)).foregroundStyle(Color.brown)
                            FlowLayout {
                                ForEach(c.children, id: \.self) { s in
                                    Chip(text: s.title) { router.link(s.url, title: "\(nice(c.title)) · \(s.title)") }
                                }
                            }
                        }
                        .padding(.horizontal, 18).padding(.top, 14).padding(.bottom, 12)
                    }
                    if i < group.children.count - 1 { Rectangle().fill(Color.creamDark).frame(height: 1).padding(.horizontal, 18) }
                }
            }
            .background(RoundedRectangle(cornerRadius: cardRadius).fill(Color.sand))
        }
    }
}

// MARK: - Colección

private enum SortMode: String, CaseIterable { case featured = "Destacados", new = "Novedades", up = "Precio ↑", down = "Precio ↓", az = "A-Z" }

struct CollectionView: View {
    @EnvironmentObject var store: Store
    @EnvironmentObject var router: Router
    let handle: String
    let titleArg: String
    @State private var items: [Product]?
    @State private var subs: [String] = []
    @State private var sort: SortMode = .featured
    @State private var onlyAvail = false

    var title: String { titleArg.isEmpty ? (store.collections[handle]?.title ?? "Colección") : titleArg }

    var list: [Product] {
        var l = items ?? []
        if onlyAvail { l = l.filter(\.available) }
        switch sort {
        case .featured: return l.sorted { ($0.available ? 0 : 1) < ($1.available ? 0 : 1) }
        case .new: return l.sorted { $0.publishedAt > $1.publishedAt }
        case .up: return l.sorted { $0.minPrice < $1.minPrice }
        case .down: return l.sorted { $0.minPrice > $1.minPrice }
        case .az: return l.sorted { norm($0.title) < norm($1.title) }
        }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                Text(title).font(F.display).foregroundStyle(Color.ink).lineLimit(2)
                if let d = store.collections[handle]?.description, !d.isEmpty {
                    Text(d).font(F.regular(14.5)).foregroundStyle(Color.ink.opacity(0.75)).lineLimit(3).padding(.top, 6)
                }
                if let items, !items.isEmpty {
                    Text("\(items.count) productos").font(F.small).foregroundStyle(Color.ink.opacity(0.6)).padding(.top, 4)
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            Chip(text: onlyAvail ? "✓ Disponibles" : "Disponibles", selected: onlyAvail) { onlyAvail.toggle() }
                            ForEach(SortMode.allCases, id: \.self) { s in Chip(text: s.rawValue, selected: sort == s) { sort = s } }
                        }
                    }.padding(.top, 14)
                }
                Group {
                    if items == nil { ProgressView().tint(Color.brown).frame(maxWidth: .infinity).padding(60) }
                    else if !subs.isEmpty {
                        LazyVGrid(columns: grid, spacing: 14) {
                            ForEach(subs, id: \.self) { h in
                                let c = store.collections[h]
                                CollectionCard(title: c?.title ?? h, image: c?.image ?? guessImage(h, store.products)) { router.push(.collection(h, c?.title ?? "")) }
                            }
                        }
                    } else if list.isEmpty {
                        EmptyStateView(icon: "slider.horizontal.3", title: "Nada por aquí",
                                       text: onlyAvail ? "No hay productos disponibles ahora mismo en esta colección." : "Esta colección está vacía por ahora.")
                    } else {
                        LazyVGrid(columns: grid, spacing: 20) { ForEach(list) { ProductCard(product: $0) } }
                    }
                }.padding(.top, 20)
            }
            .padding(.horizontal, 20).padding(.bottom, 32)
        }
        .background(Color.cream.ignoresSafeArea())
        .navigationBarTitleDisplayMode(.inline)
        .task(id: handle) {
            let ps = await store.collectionProducts(handle)
            if ps.isEmpty && handle != "all" {
                subs = await store.subCollections(handle)
                // colección informativa sin productos ni subcolecciones → su página web dentro de la app
                if subs.isEmpty, let u = URL(string: "\(BASE)/collections/\(handle.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? handle)") {
                    router.back(); router.push(.web(u, title)); return
                }
            }
            items = ps
        }
    }
}

// MARK: - Búsqueda

struct SearchView: View {
    @EnvironmentObject var store: Store
    @State private var q = ""
    @FocusState private var focused: Bool
    private let suggestions = ["Quemador", "Wax melts", "Navidad", "Pack", "Coche", "Vainilla", "Canela", "Velas de té", "Jelly"]

    var results: [Product] {
        let words = norm(q).split(separator: " ").map(String.init).filter { $0.count >= 2 }
        guard !words.isEmpty else { return [] }
        return store.products.filter { p in let t = p.searchText; return words.allSatisfy { t.contains($0) } }
            .sorted { a, b in
                let sa = words.filter { norm(a.title).contains($0) }.count, sb = words.filter { norm(b.title).contains($0) }.count
                return sa != sb ? sa > sb : (a.available && !b.available)
            }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 10) {
                    Image(systemName: "magnifyingglass").foregroundStyle(Color.ink.opacity(0.6))
                    TextField("¿Qué aroma buscas?", text: $q).font(F.body).foregroundStyle(Color.ink)
                        .focused($focused).submitLabel(.search).autocorrectionDisabled()
                        .onSubmit { store.saveSearch(q) }
                    if !q.isEmpty { Button { q = "" } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(Color.ink.opacity(0.5)) } }
                }
                .padding(.horizontal, 16).frame(height: 50).liquidGlass(Capsule(), interactive: true)

                if q.trimmingCharacters(in: .whitespaces).isEmpty {
                    if !store.recent.isEmpty {
                        Text("Búsquedas recientes").font(F.bold(14)).foregroundStyle(Color.ink).padding(.top, 22)
                        ForEach(store.recent, id: \.self) { r in
                            Button { q = r } label: {
                                HStack(spacing: 12) { Image(systemName: "clock.arrow.circlepath").opacity(0.5); Text(r).font(F.body); Spacer() }
                                    .foregroundStyle(Color.ink).padding(.vertical, 10).contentShape(Rectangle())
                            }.buttonStyle(.plain)
                        }
                    }
                    Text("Sugerencias").font(F.bold(14)).foregroundStyle(Color.ink).padding(.top, 22).padding(.bottom, 10)
                    FlowLayout { ForEach(suggestions, id: \.self) { s in Chip(text: s) { q = s; store.saveSearch(s) } } }
                } else if results.isEmpty {
                    EmptyStateView(icon: "magnifyingglass", title: "Sin resultados", text: "Prueba con otra palabra, como «quemador» o «melts».")
                } else {
                    Text("\(results.count) resultados").font(F.small).foregroundStyle(Color.ink.opacity(0.6)).padding(.vertical, 14)
                    LazyVGrid(columns: grid, spacing: 20) { ForEach(results) { ProductCard(product: $0).simultaneousGesture(TapGesture().onEnded { store.saveSearch(q) }) } }
                }
            }
            .padding(.horizontal, 20).padding(.top, 8).padding(.bottom, 32)
        }
        .scrollDismissesKeyboard(.interactively)
        .background(Color.cream.ignoresSafeArea())
        .navigationTitle("Buscar").navigationBarTitleDisplayMode(.inline)
        .onAppear { focused = true }
    }
}

// MARK: - Favoritos

struct FavoritesView: View {
    @EnvironmentObject var store: Store
    @EnvironmentObject var router: Router
    var body: some View {
        let list = store.products.filter { store.favorites.contains($0.handle) }
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                Text("Favoritos").font(F.display).foregroundStyle(Color.ink).padding(.top, 12)
                if list.isEmpty {
                    EmptyStateView(icon: "heart", title: "Aún no tienes favoritos", text: "Toca el corazón de cualquier producto para guardarlo aquí.",
                                   action: "Explorar la tienda") { router.go(.explore) }.padding(.top, 30)
                } else {
                    Text("\(list.count) guardados").font(F.small).foregroundStyle(Color.ink.opacity(0.6))
                    LazyVGrid(columns: grid, spacing: 20) { ForEach(list) { ProductCard(product: $0) } }.padding(.top, 18)
                }
            }
            .padding(.horizontal, 20).padding(.bottom, 32)
        }
        .background(Color.cream.ignoresSafeArea())
        .toolbar(.hidden, for: .navigationBar)
    }
}
