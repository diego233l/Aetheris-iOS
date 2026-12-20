import SwiftUI
import UserNotifications

enum Route: Hashable {
    case product(String)
    case collection(String, String)
    case web(URL, String)
    case search
    case orders
    case order(String)
    case addresses
    case address(String)
    case personal
}

enum Tab: Hashable { case home, explore, favorites, cart, profile }

/// Navegación global: una pila por pestaña, como en Android.
@MainActor
final class Router: ObservableObject {
    static let shared = Router()
    @Published var tab: Tab = .home
    @Published var paths: [Tab: [Route]] = [.home: [], .explore: [], .favorites: [], .cart: [], .profile: []]
    @Published var toast: String?

    func binding(_ t: Tab) -> Binding<[Route]> {
        Binding(get: { self.paths[t] ?? [] }, set: { self.paths[t] = $0 })
    }

    func push(_ r: Route) { paths[tab, default: []].append(r) }
    func back() { if !(paths[tab] ?? []).isEmpty { paths[tab]?.removeLast() } }
    func go(_ t: Tab) {
        if tab == t { paths[t] = [] } // segundo toque en la pestaña: vuelve al inicio
        tab = t
    }

    /// Enlace de la web/portada: producto o colección en nativo; el resto en la web interna.
    func link(_ link: String?, title: String = "") {
        switch Links.route(link) {
        case .product(let h): push(.product(h))
        case .collection(let h): push(.collection(h, title))
        case .web(let u): push(.web(u, title))
        case nil: break
        }
    }

    func show(_ msg: String) {
        toast = msg
        Task { try? await Task.sleep(nanoseconds: 2_200_000_000); if toast == msg { withAnimation { toast = nil } } }
    }
}

final class AppDelegate: NSObject, UIApplicationDelegate, UNUserNotificationCenterDelegate {
    func application(_ application: UIApplication, didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        UNUserNotificationCenter.current().delegate = self
        Notifier.register()
        return true
    }

    // Tocar un aviso abre la ficha del producto
    func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse) async {
        let handle = Links.safeHandle(response.notification.request.content.userInfo["product"] as? String)
        await MainActor.run {
            guard let handle else { return }
            Router.shared.tab = .home
            Router.shared.paths[.home] = [.product(handle)]
        }
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification) async -> UNNotificationPresentationOptions {
        [.banner, .sound]
    }
}

@main
struct AetherisApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) var delegate
    @StateObject private var store = Store.shared
    @StateObject private var router = Router.shared
    @Environment(\.scenePhase) private var phase

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(store)
                .environmentObject(router)
                .environmentObject(AccountStore.shared)
                .preferredColorScheme(.light)
                .task { await store.refresh() }
        }
        .onChange(of: phase) { p in
            if p == .active { Task { await Notifier.checkIfStale() } }
            if p == .background { Notifier.schedule() }
        }
    }
}

struct RootView: View {
    @EnvironmentObject var store: Store
    @EnvironmentObject var router: Router
    @State private var offline = false
    @AppStorage("perm_asked") private var permAsked = false

    var ready: Bool { !store.products.isEmpty && !offline }

    var body: some View {
        ZStack {
            TabView(selection: Binding(get: { router.tab }, set: { router.go($0) })) {
                stack(.home) { HomeView() }
                    .tabItem { Label("Inicio", systemImage: "house") }.tag(Tab.home)
                stack(.explore) { ExploreView() }
                    .tabItem { Label("Explorar", systemImage: "magnifyingglass") }.tag(Tab.explore)
                stack(.favorites) { FavoritesView() }
                    .tabItem { Label("Favoritos", systemImage: "heart") }.tag(Tab.favorites)
                stack(.cart) { CartView() }
                    .tabItem { Label("Carrito", systemImage: "bag") }.tag(Tab.cart)
                    .badge(store.cart.reduce(0) { $0 + $1.qty })
                stack(.profile) { ProfileView() }
                    .tabItem { Label("Perfil", systemImage: "person") }.tag(Tab.profile)
            }
            .tint(Color.brown)

            if let t = router.toast {
                VStack {
                    Spacer()
                    HStack(spacing: 12) {
                        Image(systemName: "checkmark.circle.fill")
                        Text(t).font(F.label)
                        Spacer()
                        if t.hasPrefix("Añadido") { Button("Ver carrito") { router.toast = nil; router.go(.cart) }.font(F.bold(14)) }
                    }
                    .foregroundStyle(Color.cream).padding(16)
                    .liquidGlass(RoundedRectangle(cornerRadius: 22, style: .continuous), tint: Color.espresso.opacity(0.85), fallback: .espresso)
                    .padding(.horizontal, 16).padding(.bottom, 96)
                }
                .transition(.move(edge: .bottom).combined(with: .opacity))
            }

            // pantalla de carga (continúa el arranque) mientras no hay catálogo o no hay conexión
            if !ready {
                LoadingView().transition(.opacity.combined(with: .scale(scale: 1.08)))
            }
        }
        .animation(.easeOut(duration: 0.45), value: ready)
        .animation(.spring(response: 0.35), value: router.toast)
        .onAppear { offline = !store.online }
        .task(id: store.online) {
            // sin conexión la app no entra; si se cae durante el uso, se esperan 2 s (cortes momentáneos)
            if store.online { offline = false }
            else { try? await Task.sleep(nanoseconds: 2_000_000_000); if !store.online { offline = true } }
        }
        .task(id: ready) {
            if ready && !permAsked && ProcessInfo.processInfo.environment["AE_SCREEN"] == nil {
                try? await Task.sleep(nanoseconds: 1_500_000_000); permAsked = true; Notifier.requestPermission()
            }
            #if DEBUG
            if ready { ScreenshotMode.apply(store: store, router: router) }
            #endif
        }
    }

    @ViewBuilder
    private func stack<V: View>(_ t: Tab, @ViewBuilder _ root: () -> V) -> some View {
        NavigationStack(path: router.binding(t)) {
            root()
                .navigationDestination(for: Route.self) { r in
                    switch r {
                    case .product(let h): ProductView(handle: h)
                    case .collection(let h, let title): CollectionView(handle: h, titleArg: title)
                    case .web(let u, let title): WebScreen(url: u, title: title)
                    case .search: SearchView()
                    case .orders: OrdersView()
                    case .order(let id): OrderView(id: id)
                    case .addresses: AddressesView()
                    case .address(let id): AddressEditView(id: id)
                    case .personal: PersonalView()
                    }
                }
        }
    }
}

struct LoadingView: View {
    @EnvironmentObject var store: Store
    @State private var spinning = false
    @State private var slow = false

    var body: some View {
        let offline = !store.online
        let failed = offline || store.error
        ZStack {
            Color.brown.ignoresSafeArea()
            Image("LogoWhite").resizable().scaledToFit().frame(width: 120, height: 120)
                .rotationEffect(.degrees(spinning ? 360 : 0))
                .animation(slow || failed ? .linear(duration: 1.6).repeatForever(autoreverses: false) : .default, value: spinning)
            VStack {
                Spacer()
                if failed {
                    VStack(spacing: 4) {
                        Text("Sin conexión").font(F.title)
                        Text(offline ? "Activa el wifi o los datos móviles para continuar" : "No se puede conectar con la tienda. Reintentando…")
                            .font(F.small).opacity(0.85).multilineTextAlignment(.center)
                    }
                    .foregroundStyle(Color.cream).padding(.horizontal, 32).padding(.bottom, 64)
                    .transition(.opacity)
                }
            }
        }
        .animation(.easeOut(duration: 0.4), value: failed)
        .task {
            try? await Task.sleep(nanoseconds: 1_200_000_000)
            slow = true; spinning = true
        }
        .onChange(of: failed) { f in if f { slow = true; spinning = true } }
        .task(id: store.error) {
            // con red pero sin respuesta de la tienda: reintento cada 4 s
            while store.error && store.online && !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 4_000_000_000)
                await store.refresh(force: true)
            }
        }
    }
}

#if DEBUG
/// Solo para las capturas automáticas en el simulador (variable de entorno que únicamente pone `simctl`).
enum ScreenshotMode {
    @MainActor static func apply(store: Store, router: Router) {
        guard let screen = ProcessInfo.processInfo.environment["AE_SCREEN"] else { return }
        let parts = screen.split(separator: ":", maxSplits: 1).map(String.init)
        switch parts[0] {
        case "explore": router.tab = .explore
        case "favorites":
            for p in store.products.filter(\.available).dropFirst(5).prefix(4) where !store.favorites.contains(p.handle) { store.toggleFavorite(p.handle) }
            router.tab = .favorites
        case "profile": router.tab = .profile
        case "cart":
            store.clearCart()
            for (i, p) in store.products.filter(\.available).prefix(3).enumerated() { if let v = p.variants.first(where: \.available) { store.addToCart(p, v, qty: i + 1) } }
            router.tab = .cart
        case "product":
            let h = parts.count > 1 ? parts[1] : (store.products.first { $0.hasRealVariants && $0.available }?.handle ?? "")
            router.tab = .home; router.paths[.home] = [.product(h)]
        case "soldout":
            if let p = store.products.first(where: { !$0.available }) { router.tab = .home; router.paths[.home] = [.product(p.handle)] }
        case "collection": router.tab = .home; router.paths[.home] = [.collection(parts.count > 1 ? parts[1] : "quemadores", "Quemadores")]
        case "search": router.tab = .home; router.paths[.home] = [.search]
        default: break
        }
    }
}
#endif
